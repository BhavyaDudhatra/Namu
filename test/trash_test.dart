import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:namu/shared/models/ledger_transaction.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late SettlementRepository settlement;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_trash_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    settlement = SettlementRepository(AppDatabase.instance, activity);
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

  group('Trash (soft delete)', () {
    test('delete hides from live queries and restore brings it back', () async {
      final eid = await addEntity();
      final loan = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 500000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
      );
      final repayment = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 500000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '11:00',
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: repayment,
        amountPaise: 500000,
      );
      expect(
        (await settlement.summaryForRecoverable(loan)).allocatedPaise,
        500000,
      );

      await transactions.delete(repayment);
      expect(await transactions.getById(repayment), isNull);
      expect(await transactions.count(), 1);
      expect(await transactions.query(const TransactionFilter()), hasLength(1));
      // Allocation stays stored but inactive while the repayment is trashed.
      expect((await settlement.summaryForRecoverable(loan)).allocatedPaise, 0);
      expect(
        (await settlement.summaryForRecoverable(loan)).remainingPaise,
        500000,
      );
      final trashed = await transactions.listDeleted();
      expect(trashed.single.id, repayment);
      expect(trashed.single.isDeleted, isTrue);
      expect(trashed.single.deletedAt, isNotNull);

      await transactions.restore(repayment);
      expect(await transactions.getById(repayment), isNotNull);
      expect(await transactions.listDeleted(), isEmpty);
      expect(
        (await settlement.summaryForRecoverable(loan)).allocatedPaise,
        500000,
      );
      expect(await transactions.count(), 2);
    });

    test('purge permanently removes and returns attachment files', () async {
      final eid = await addEntity();
      final loan = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 500000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
        attachments: [
          TransactionAttachment(
            transactionId: 0,
            filePath: '${tempDir.path}/receipt.jpg',
            fileType: 'image',
            fileName: 'receipt.jpg',
            createdAt: now,
          ),
        ],
      );
      final repayment = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 500000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '11:00',
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: repayment,
        amountPaise: 500000,
      );

      await transactions.delete(loan);
      final files = await transactions.purge(loan);
      expect(files, hasLength(1));
      expect(files.single.fileName, 'receipt.jpg');
      expect(await transactions.listDeleted(), isEmpty);
      expect(await settlement.allocationsForRecoverable(loan), isEmpty);
      // The repayment is still live and now unallocated.
      expect(await transactions.getById(repayment), isNotNull);
      expect(await settlement.unallocatedReceive(repayment), 500000);
    });

    test('purgeAllDeleted empties trash', () async {
      final eid = await addEntity();
      final a = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
      );
      final b = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 100000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '11:00',
      );
      await transactions.deleteMany([a, b]);
      expect(await transactions.listDeleted(), hasLength(2));

      await transactions.purgeAllDeleted();
      expect(await transactions.listDeleted(), isEmpty);
      expect(await transactions.count(), 0);
    });

    test('backup and restore preserve trashed state', () async {
      final eid = await addEntity();
      final id = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
      );
      await transactions.delete(id);

      final service = BackupService(AppDatabase.instance);
      final bytes = await service.createBackupBytes();
      await AppDatabase.instance.deleteDatabaseFile();
      await service.restore(bytes: bytes, makeSafetyBackup: false);

      expect(await transactions.query(const TransactionFilter()), isEmpty);
      final trashed = await transactions.listDeleted();
      expect(trashed.single.id, id);
      await transactions.restore(id);
      expect(await transactions.getById(id), isNotNull);
    });

    test('v10 migrates to v11 additively with rows live', () async {
      await AppDatabase.instance.close();
      final path = p.join(
        await databaseFactory.getDatabasesPath(),
        AppConstants.databaseName,
      );
      await databaseFactory.deleteDatabase(path);
      final raw = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 10,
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
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.insert('transactions', {
              'entity_id': 1,
              'transaction_type': 'send',
              'amount_paise': 75000,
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
      expect(columns.map((row) => row['name']), contains('deleted_at'));
      final rows = await db.query('transactions');
      expect(rows.single['amount_paise'], 75000);
      expect(rows.single['deleted_at'], isNull);
    });
  });
}
