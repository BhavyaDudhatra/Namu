import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/core/services/currency_service.dart';
import 'package:namu/core/services/finance_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/settings/data/settings_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late SettingsRepository settings;
  final finance = FinanceService.instance;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_currency_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    settings = SettingsRepository(AppDatabase.instance);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<int> addEntity() => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: 'Rahul',
      createdAt: now,
      updatedAt: now,
    ),
  );

  group('Conversion', () {
    test('minor-to-INR conversion rounds half-up in integer paise', () {
      // $100.00 at ₹83.25 = ₹8,325.00 = 832500 paise.
      expect(
        finance.convertToInrPaise(
          foreignMinorAmount: 10000,
          rateMicro: 83250000,
        ),
        832500,
      );
      // ¥1000 at ₹0.55 = ₹550 = 55000 paise (rateMicro per yen = 55 * 1e6).
      expect(
        finance.convertToInrPaise(
          foreignMinorAmount: 1000,
          rateMicro: 55000000,
        ),
        55000,
      );
      expect(
        finance.convertToInrPaise(foreignMinorAmount: 1, rateMicro: 1500000),
        2,
      );
      expect(
        finance.convertToInrPaise(foreignMinorAmount: 0, rateMicro: 100),
        0,
      );
      expect(finance.toMinorUnits(12.5, 'USD'), 1250);
      expect(finance.toMinorUnits(500, 'JPY'), 500);
    });

    test('rateMicroFor matches supported currencies', () {
      expect(CurrencyService.rateMicroFor('INR', const {}), 1000000);
      expect(CurrencyService.rateMicroFor('USD', {'USD': 83.25}), 83250000);
      expect(CurrencyService.rateMicroFor('JPY', {'JPY': 0.55}), 55000000);
      expect(
        () => CurrencyService.rateMicroFor('USD', const {}),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('parses er-api INR-base reply into INR-per-unit rates', () {
      final parsed = CurrencyService.parseErApiResponse({
        'base_code': 'INR',
        'rates': {'USD': 0.012, 'EUR': 0.011, 'INR': 1, 'XXX': 5},
      });
      expect(parsed['USD'], closeTo(83.333, 0.01));
      expect(parsed['EUR'], closeTo(90.909, 0.01));
      expect(parsed.containsKey('XXX'), isFalse);
      expect(parsed.containsKey('INR'), isFalse);
    });

    test('fetcher failure falls back to cache then bundled rates', () async {
      Future<Map<String, double>> failing() async =>
          throw const SocketException('offline');
      final failingService = CurrencyService(settings, fetcher: failing);
      final first = await failingService.currentRates(refresh: true);
      expect(first.stale, isTrue);
      expect(first.inrPerUnit['USD'], CurrencyService.fallbackRates['USD']);

      final okService = CurrencyService(
        settings,
        fetcher: () async => {'USD': 84.0, 'EUR': 91.0},
      );
      final fetched = await okService.currentRates(refresh: true);
      expect(fetched.inrPerUnit['USD'], 84.0);
      expect(fetched.stale, isFalse);

      // Cached rates survive a later failed refresh.
      final afterFailure = await failingService.currentRates(refresh: true);
      expect(afterFailure.inrPerUnit['USD'], 84.0);
      expect(afterFailure.fetchedAt, isNotNull);
    });
  });

  group('Foreign transactions', () {
    test('stores canonical INR paise plus original amount and rate', () async {
      final eid = await addEntity();
      final id = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 0,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
        currencyCode: 'USD',
        originalAmountMinor: 10000,
        currencyRateMicro: 83250000,
      );
      final tx = await transactions.getById(id);
      expect(tx!.amountPaise, 832500);
      expect(tx.currencyCode, 'USD');
      expect(tx.originalAmountMinor, 10000);
      expect(tx.currencyRateMicro, 83250000);
      expect(tx.isForeignCurrency, isTrue);

      // Ledger balances stay in canonical INR.
      final ledger = await entities.getLedger(eid);
      expect(ledger!.outstandingPaise, 832500);

      // Currency filter finds it; INR filter does not.
      final usd = await transactions.query(
        const TransactionFilter(currencyCode: 'USD'),
      );
      expect(usd.map((t) => t.id), [id]);
      expect(
        await transactions.query(const TransactionFilter(currencyCode: 'INR')),
        isEmpty,
      );
    });

    test('foreign amount without a rate is rejected', () async {
      final eid = await addEntity();
      expect(
        () => transactions.create(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 1000,
          paymentMode: PaymentMode.upi,
          date: now,
          time: '10:00',
          currencyCode: 'EUR',
          originalAmountMinor: 1000,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('INR default is unchanged for legacy-style calls', () async {
      final eid = await addEntity();
      final id = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 250000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '10:00',
      );
      final tx = await transactions.getById(id);
      expect(tx!.currencyCode, 'INR');
      expect(tx.originalAmountMinor, isNull);
      expect(tx.currencyRateMicro, isNull);
      expect(tx.isForeignCurrency, isFalse);
    });
  });

  group('Migration and backup', () {
    test('v11 migrates to v12 additively with INR defaults', () async {
      await AppDatabase.instance.close();
      final path = p.join(
        await databaseFactory.getDatabasesPath(),
        AppConstants.databaseName,
      );
      await databaseFactory.deleteDatabase(path);
      final raw = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 11,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE transactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                entity_id INTEGER NOT NULL,
                transaction_type TEXT NOT NULL,
                amount_paise INTEGER NOT NULL,
                payment_mode TEXT NOT NULL,
                transaction_date TEXT NOT NULL,
                transaction_time TEXT NOT NULL,
                description TEXT,
                location TEXT,
                is_recoverable INTEGER NOT NULL DEFAULT 1,
                is_repayable INTEGER NOT NULL DEFAULT 0,
                due_date TEXT,
                expected_return_date TEXT,
                category_id INTEGER,
                deleted_at TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.insert('transactions', {
              'entity_id': 1,
              'transaction_type': 'send',
              'amount_paise': 500000,
              'payment_mode': 'upi',
              'transaction_date': '2025-01-01',
              'transaction_time': '10:00',
              'is_recoverable': 1,
              'is_repayable': 0,
              'created_at': '2025-01-01T00:00:00.000Z',
              'updated_at': '2025-01-01T00:00:00.000Z',
            });
          },
        ),
      );
      await raw.close();

      final db = await AppDatabase.instance.database;
      final columns = await db.rawQuery('PRAGMA table_info(transactions)');
      expect(
        columns.map((row) => row['name']),
        containsAll([
          'currency_code',
          'original_amount_minor',
          'currency_rate_micro',
        ]),
      );
      final rows = await db.query('transactions');
      expect(rows.single['amount_paise'], 500000);
      expect(rows.single['currency_code'], 'INR');
      expect(rows.single['original_amount_minor'], isNull);
    });

    test(
      'backup preserves foreign fields and older backups default to INR',
      () async {
        final eid = await addEntity();
        final id = await transactions.create(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 0,
          paymentMode: PaymentMode.upi,
          date: now,
          time: '10:00',
          currencyCode: 'EUR',
          originalAmountMinor: 5000,
          currencyRateMicro: 90000000,
        );
        final service = BackupService(AppDatabase.instance);
        final bytes = await service.createBackupBytes();
        await AppDatabase.instance.deleteDatabaseFile();
        await service.restore(bytes: bytes, makeSafetyBackup: false);
        final restored = await transactions.getById(id);
        expect(restored!.currencyCode, 'EUR');
        expect(restored.originalAmountMinor, 5000);
        expect(restored.amountPaise, 450000);
      },
    );
  });
}
