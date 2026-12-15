import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/transactions/data/recurring_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_recur_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Recurring transactions', () {
    test('migrates v6 database to v8 with recurring tables', () async {
      await AppDatabase.instance.close();
      final path = p.join(
        await databaseFactory.getDatabasesPath(),
        AppConstants.databaseName,
      );
      await databaseFactory.deleteDatabase(path);
      final raw = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 6,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, version) async {
            await db.execute(
              "CREATE TABLE entities (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type TEXT NOT NULL, phone TEXT, email TEXT, address TEXT, notes TEXT, opening_balance_paise INTEGER NOT NULL DEFAULT 0, opening_balance_type TEXT NOT NULL DEFAULT 'none', credit_limit_paise INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL, is_archived INTEGER NOT NULL DEFAULT 0)",
            );
            await db.execute(
              "CREATE TABLE categories (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL COLLATE NOCASE UNIQUE, color_value INTEGER NOT NULL, is_archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE tags (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL COLLATE NOCASE UNIQUE, is_archived INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, entity_id INTEGER NOT NULL, transaction_type TEXT NOT NULL, amount_paise INTEGER NOT NULL, payment_mode TEXT NOT NULL, transaction_date TEXT NOT NULL, transaction_time TEXT NOT NULL, description TEXT, location TEXT, is_recoverable INTEGER NOT NULL DEFAULT 1, due_date TEXT, expected_return_date TEXT, category_id INTEGER, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE transaction_tags (transaction_id INTEGER NOT NULL, tag_id INTEGER NOT NULL, PRIMARY KEY (transaction_id, tag_id))",
            );
            await db.execute(
              "CREATE TABLE payment_modes (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL COLLATE NOCASE UNIQUE, created_at TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE attachments (id INTEGER PRIMARY KEY AUTOINCREMENT, transaction_id INTEGER NOT NULL, file_path TEXT NOT NULL, file_name TEXT NOT NULL, file_type TEXT NOT NULL, created_at TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE reminders (id INTEGER PRIMARY KEY AUTOINCREMENT, entity_id INTEGER, amount_paise INTEGER, due_date TEXT NOT NULL, note TEXT, status TEXT NOT NULL, notification_id INTEGER, created_at TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE activity_logs (id INTEGER PRIMARY KEY AUTOINCREMENT, action TEXT NOT NULL, entity_id INTEGER, transaction_id INTEGER, description TEXT, timestamp TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE settings (id INTEGER PRIMARY KEY AUTOINCREMENT, setting_key TEXT NOT NULL UNIQUE, setting_value TEXT NOT NULL)",
            );
            await db.execute(
              "CREATE TABLE profiles (id INTEGER PRIMARY KEY AUTOINCREMENT, profile_name TEXT NOT NULL, pin_hash TEXT, is_active INTEGER NOT NULL DEFAULT 0)",
            );
            await db.execute(
              "CREATE TABLE receivable_allocations (id INTEGER PRIMARY KEY AUTOINCREMENT, recoverable_transaction_id INTEGER NOT NULL, receive_transaction_id INTEGER NOT NULL, allocated_amount_paise INTEGER NOT NULL, created_at TEXT NOT NULL)",
            );
            await db.insert('entities', {
              'name': 'Rahul',
              'type': 'person',
              'opening_balance_paise': 0,
              'opening_balance_type': 'none',
              'created_at': '2025-01-01T00:00:00.000Z',
              'updated_at': '2025-01-01T00:00:00.000Z',
              'is_archived': 0,
            });
          },
        ),
      );
      await raw.close();

      // Open through the app so v6->v8 migration runs.
      final db = await AppDatabase.instance.database;
      final tables = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table'",
      )).map((r) => r['name'] as String).toSet();
      expect(tables.contains('recurring_rules'), isTrue);
      expect(tables.contains('recurring_rule_tags'), isTrue);
      expect(tables.contains('recurring_occurrences'), isTrue);
      final rows = await db.query('entities');
      expect(rows.single['name'], 'Rahul');
    });

    test(
      'creates pending occurrences and manual generation is idempotent',
      () async {
        await AppDatabase.instance.deleteDatabaseFile();
        final db = await AppDatabase.instance.database;
        final activity = ActivityLogRepository(AppDatabase.instance);
        final txRepo = TransactionRepository(AppDatabase.instance, activity);
        final recur = RecurringRepository(
          AppDatabase.instance,
          txRepo,
          activity,
        );

        final entityId = await db.insert('entities', {
          'name': 'Ravi',
          'type': 'person',
          'opening_balance_paise': 0,
          'opening_balance_type': 'none',
          'created_at': '2025-01-01T00:00:00.000Z',
          'updated_at': '2025-01-01T00:00:00.000Z',
          'is_archived': 0,
        });

        final ruleId = await recur.create(
          entityId: entityId,
          type: TransactionType.send,
          amountPaise: 10000,
          paymentModeKey: 'upi',
          frequency: RecurrenceFrequency.monthly,
          interval: 1,
          startDate: DateTime(2025, 1, 1),
          nextDueDate: DateTime(2025, 1, 1),
          autoCreate: false,
          description: 'Rent',
          isRecoverable: false,
        );

        final generated = await recur.processDue(today: DateTime(2025, 3, 5));
        expect(generated, 0);
        final occs = await recur.occurrencesForRule(ruleId);
        expect(occs.length, 3);
        expect(
          occs
              .where((o) => o.status == RecurrenceOccurrenceStatus.pending)
              .length,
          3,
        );

        final rule = await recur.getById(ruleId);
        expect(rule, isNotNull);
        final first = occs.last; // oldest
        final did = await recur.generateOccurrence(
          occurrenceId: first.id!,
          rule: rule!,
          scheduledDate: first.scheduledDate,
        );
        expect(did, isTrue);
        final didAgain = await recur.generateOccurrence(
          occurrenceId: first.id!,
          rule: rule,
          scheduledDate: first.scheduledDate,
        );
        expect(didAgain, isFalse);

        final txs = await txRepo.query(const TransactionFilter());
        expect(txs.length, 1);
        expect(txs.single.amountPaise, 10000);
        expect(txs.single.description, 'Rent');
        final occsAfter = await recur.occurrencesForRule(ruleId);
        expect(
          occsAfter
              .where((o) => o.status == RecurrenceOccurrenceStatus.generated)
              .length,
          1,
        );
      },
    );

    test(
      'auto-create generates missed due transactions without duplicates',
      () async {
        await AppDatabase.instance.deleteDatabaseFile();
        final db = await AppDatabase.instance.database;
        final activity = ActivityLogRepository(AppDatabase.instance);
        final txRepo = TransactionRepository(AppDatabase.instance, activity);
        final recur = RecurringRepository(
          AppDatabase.instance,
          txRepo,
          activity,
        );

        final entityId = await db.insert('entities', {
          'name': 'Shop',
          'type': 'business',
          'opening_balance_paise': 0,
          'opening_balance_type': 'none',
          'created_at': '2025-01-01T00:00:00.000Z',
          'updated_at': '2025-01-01T00:00:00.000Z',
          'is_archived': 0,
        });

        await recur.create(
          entityId: entityId,
          type: TransactionType.receive,
          amountPaise: 2500,
          paymentModeKey: 'cash',
          frequency: RecurrenceFrequency.daily,
          interval: 1,
          startDate: DateTime(2025, 1, 1),
          nextDueDate: DateTime(2025, 1, 1),
          autoCreate: true,
        );

        final g1 = await recur.processDue(today: DateTime(2025, 1, 3));
        expect(g1, 3);
        final g2 = await recur.processDue(today: DateTime(2025, 1, 3));
        expect(g2, 0);
        final txs = await txRepo.query(const TransactionFilter());
        expect(txs.length, 3);
      },
    );

    test(
      'backup and restore includes recurring rules and occurrences',
      () async {
        await AppDatabase.instance.deleteDatabaseFile();
        final db = await AppDatabase.instance.database;
        final activity = ActivityLogRepository(AppDatabase.instance);
        final txRepo = TransactionRepository(AppDatabase.instance, activity);
        final recur = RecurringRepository(
          AppDatabase.instance,
          txRepo,
          activity,
        );

        final entityId = await db.insert('entities', {
          'name': 'Asha',
          'type': 'person',
          'opening_balance_paise': 0,
          'opening_balance_type': 'none',
          'created_at': '2025-01-01T00:00:00.000Z',
          'updated_at': '2025-01-01T00:00:00.000Z',
          'is_archived': 0,
        });
        await recur.create(
          entityId: entityId,
          type: TransactionType.send,
          amountPaise: 5000,
          paymentModeKey: 'cash',
          frequency: RecurrenceFrequency.weekly,
          interval: 1,
          startDate: DateTime(2025, 1, 1),
          nextDueDate: DateTime(2025, 1, 1),
          autoCreate: false,
        );
        await recur.processDue(today: DateTime(2025, 1, 8));

        final service = BackupService(AppDatabase.instance);
        final bytes = await service.createBackupBytes();

        await AppDatabase.instance.deleteDatabaseFile();
        await AppDatabase.instance.database;
        final result = await BackupService(AppDatabase.instance)
            .restore(bytes: bytes, makeSafetyBackup: false);

        expect(result.recurringRules, 1);
        expect(result.recurringOccurrences, greaterThan(0));
        final db2 = await AppDatabase.instance.database;
        final rules = await db2.query('recurring_rules');
        final occs = await db2.query('recurring_occurrences');
        expect(rules.length, 1);
        expect(occs.isNotEmpty, isTrue);
      },
    );
  });
}
