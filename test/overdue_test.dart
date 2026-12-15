import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/core/services/finance_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/dashboard/data/dashboard_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/reports/data/overdue_repository.dart';
import 'package:namu/features/reports/data/report_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:namu/shared/models/overdue.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final finance = FinanceService.instance;
  final now = DateTime(2025, 3, 10, 12, 0);

  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late SettlementRepository settlement;
  late OverdueRepository overdue;
  late DashboardRepository dashboard;
  late ReportRepository reports;
  late BackupService backup;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_overdue_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    settlement = SettlementRepository(AppDatabase.instance);
    overdue = OverdueRepository(AppDatabase.instance, settlement);
    dashboard = DashboardRepository(
      AppDatabase.instance,
      entities,
      transactions,
      overdue,
    );
    reports = ReportRepository(entities, transactions, overdue);
    backup = BackupService(AppDatabase.instance);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  Future<int> entity({
    String name = 'Rahul',
    EntityType type = EntityType.person,
    int? creditLimitPaise,
  }) {
    return entities.create(
      LedgerEntity(
        type: type,
        name: name,
        creditLimitPaise: creditLimitPaise,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<int> send({
    required int entityId,
    required int amountPaise,
    DateTime? dueDate,
    DateTime? expectedReturnDate,
    bool isRecoverable = true,
    DateTime? date,
  }) {
    return transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: amountPaise,
      paymentMode: PaymentMode.upi,
      date: date ?? now.subtract(const Duration(days: 30)),
      time: '10:00',
      isRecoverable: isRecoverable,
      dueDate: dueDate,
      expectedReturnDate: expectedReturnDate,
    );
  }

  Future<int> receive({required int entityId, required int amountPaise}) {
    return transactions.create(
      entityId: entityId,
      type: TransactionType.receive,
      amountPaise: amountPaise,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '11:00',
    );
  }

  group('FinanceService date and credit arithmetic', () {
    test('days past uses calendar days and cannot be wrong at DST', () {
      expect(
        finance.daysPast(
          date: DateTime(2025, 3, 8, 23, 59),
          now: DateTime(2025, 3, 9, 0, 1),
        ),
        1,
      );
      expect(
        finance.daysPast(
          date: DateTime(2025, 3, 9, 12),
          now: DateTime(2025, 3, 10, 11),
        ),
        1,
      );
      expect(
        finance.daysPast(
          date: DateTime(2025, 3, 12),
          now: DateTime(2025, 3, 10),
        ),
        0,
      );
    });

    test('aging boundaries are 0, 30, 31, 60 and 61 days', () {
      final anchor = DateTime(2025, 1, 31);
      expect(
        finance.agingBucket(dueDate: anchor, now: anchor),
        AgingBucket.notDue,
      );
      expect(
        finance.agingBucket(dueDate: DateTime(2025, 1, 30), now: anchor),
        AgingBucket.overdue0To30,
      );
      expect(
        finance.agingBucket(dueDate: DateTime(2025, 1, 1), now: anchor),
        AgingBucket.overdue0To30,
      );
      expect(
        finance.agingBucket(dueDate: DateTime(2024, 12, 31), now: anchor),
        AgingBucket.overdue31To60,
      );
      expect(
        finance.agingBucket(dueDate: DateTime(2024, 12, 2), now: anchor),
        AgingBucket.overdue31To60,
      );
      expect(
        finance.agingBucket(dueDate: DateTime(2024, 12, 1), now: anchor),
        AgingBucket.overdue61Plus,
      );
    });

    test('due date takes precedence over expected return date', () {
      final effective = finance.effectiveDueDate(
        dueDate: DateTime(2025, 3, 1),
        expectedReturnDate: DateTime(2025, 2, 1),
      );
      expect(effective, DateTime(2025, 3, 1));
      expect(
        finance.agingBucket(
          dueDate: DateTime(2025, 3, 1),
          expectedReturnDate: DateTime(2025, 2, 1),
          now: now,
        ),
        AgingBucket.overdue0To30,
      );
    });

    test('expected return date is used only as a due-date fallback', () {
      expect(
        finance.effectiveDueDate(
          dueDate: null,
          expectedReturnDate: DateTime(2025, 3, 5),
        ),
        DateTime(2025, 3, 5),
      );
      expect(
        finance.agingBucket(
          dueDate: null,
          expectedReturnDate: DateTime(2025, 3, 5),
          now: now,
        ),
        AgingBucket.overdue0To30,
      );
    });

    test('a missing effective due date is never overdue', () {
      expect(
        finance.dueStatus(dueDate: null, expectedReturnDate: null, now: now),
        RecoverableDueStatus.noDueDate,
      );
      expect(
        finance.agingBucket(dueDate: null, expectedReturnDate: null, now: now),
        AgingBucket.notDue,
      );
      expect(finance.daysPast(date: null, now: now), 0);
    });

    test('credit limit warns using recoverable outstanding only', () {
      final within = finance.creditLimitStatus(
        outstandingPaise: 40000,
        creditLimitPaise: 50000,
      );
      expect(within.isExceeded, isFalse);
      expect(within.availablePaise, 10000);

      final exceeded = finance.creditLimitStatus(
        outstandingPaise: 65000,
        creditLimitPaise: 50000,
      );
      expect(exceeded.isExceeded, isTrue);
      expect(exceeded.exceededPaise, 15000);
      expect(exceeded.availablePaise, 0);

      final unlimited = finance.creditLimitStatus(
        outstandingPaise: 500000,
        creditLimitPaise: null,
      );
      expect(unlimited.hasLimit, isFalse);
      expect(unlimited.isExceeded, isFalse);
    });

    test('remaining paise is exact integer arithmetic and never negative', () {
      expect(
        finance.remainingPaise(originalPaise: 123456, allocatedPaise: 23456),
        100000,
      );
      expect(
        finance.remainingPaise(originalPaise: 10000, allocatedPaise: 12000),
        0,
      );
    });

    test('gifts and expenses never enter the recoverable amount', () {
      final expenses = finance.nonRecoverableExpensePaise(
        totalSentPaise: 100000,
        recoverableSentPaise: 60000,
      );
      expect(expenses, 40000);
      final status = finance.creditLimitStatus(
        outstandingPaise: 60000 - 20000,
        creditLimitPaise: 50000,
      );
      expect(status.outstandingPaise, 40000);
      expect(status.availablePaise, 10000);
    });
  });

  group('Allocation-aware overdue repository', () {
    test('excludes settled, fully repaid and non-recoverable sends', () async {
      final eid = await entity();
      final settled = await send(
        entityId: eid,
        amountPaise: 50000,
        dueDate: DateTime(2025, 3, 1),
      );
      await send(
        entityId: eid,
        amountPaise: 70000,
        dueDate: DateTime(2025, 2, 1),
        isRecoverable: false,
      );
      final active = await send(
        entityId: eid,
        amountPaise: 100000,
        dueDate: DateTime(2025, 3, 8),
      );
      final repayment = await receive(entityId: eid, amountPaise: 50000);
      await settlement.allocate(
        recoverableTransactionId: settled,
        receiveTransactionId: repayment,
        amountPaise: 50000,
      );

      final items = await overdue.exposures(now: now);
      expect(items, hasLength(1));
      expect(items.single.id, active);
      expect(items.single.outstandingPaise, 100000);
      expect(
        finance.remainingPaise(originalPaise: 50000, allocatedPaise: 50000),
        0,
      );
    });

    test('unlinked receipts do not reduce overdue; linked ones do', () async {
      final eid = await entity();
      final loan = await send(
        entityId: eid,
        amountPaise: 100000,
        dueDate: DateTime(2025, 3, 5),
      );
      final repayment = await receive(entityId: eid, amountPaise: 40000);

      var items = await overdue.exposures(now: now);
      expect(items.single.outstandingPaise, 100000);
      expect(items.single.daysOverdue, 5);

      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: repayment,
        amountPaise: 40000,
      );
      items = await overdue.exposures(entityId: eid, now: now);
      expect(items.single.allocatedPaise, 40000);
      expect(items.single.outstandingPaise, 60000);
    });

    test('days overdue and the oldest overdue transaction are correct', () async {
      final older = await entity(name: 'Older');
      final newer = await entity(name: 'Newer');
      await send(
        entityId: older,
        amountPaise: 25000,
        dueDate: DateTime(2025, 2, 20),
      );
      await send(
        entityId: newer,
        amountPaise: 30000,
        dueDate: DateTime(2025, 3, 8),
      );

      final summary = await overdue.summary(now: now);
      expect(summary.totalOverduePaise, 55000);
      expect(summary.overdueTransactionCount, 2);
      expect(summary.oldestOverdue, isNotNull);
      expect(summary.oldestOverdue!.entityName, 'Older');
      expect(summary.oldestOverdue!.daysOverdue, 18);
      // Entities are ranked by overdue amount, independently of the oldest txn.
      expect(summary.entities.first.entityName, 'Newer');
    });

    test(
      'expected-return fallback and passed-return warnings are surfaced',
      () async {
        final eid = await entity();
        await send(
          entityId: eid,
          amountPaise: 40000,
          expectedReturnDate: DateTime(2025, 3, 7),
        );
        await send(
          entityId: eid,
          amountPaise: 20000,
          dueDate: DateTime(2025, 3, 20),
          expectedReturnDate: DateTime(2025, 3, 1),
          date: DateTime(2025, 2, 1),
        );

        final summary = await overdue.summary(now: now);
        final fallback = summary.exposures.firstWhere(
          (item) => item.originalPaise == 40000,
        );
        expect(fallback.effectiveDueDate, DateTime(2025, 3, 7));
        expect(fallback.daysOverdue, 3);
        expect(fallback.expectedReturnPassed, isTrue);
        expect(summary.passedExpectedReturns, hasLength(2));

        final primaryDue = summary.exposures.firstWhere(
          (item) => item.originalPaise == 20000,
        );
        expect(primaryDue.effectiveDueDate, DateTime(2025, 3, 20));
        expect(primaryDue.isOverdue, isFalse);
        expect(primaryDue.expectedReturnPassed, isTrue);
      },
    );

    test(
      'editing a due date immediately changes status and aging bucket',
      () async {
        final eid = await entity();
        final txnDate = now.subtract(const Duration(days: 30));
        final id = await send(
          entityId: eid,
          amountPaise: 40000,
          dueDate: DateTime(2025, 3, 20),
          date: txnDate,
        );

        var summary = await overdue.summary(now: now);
        var item = summary.exposures.single;
        expect(item.isUpcoming, isTrue);
        expect(item.agingBucket, AgingBucket.notDue);

        await transactions.update(
          id: id,
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 40000,
          paymentMode: PaymentMode.upi,
          date: txnDate,
          time: '10:00',
          isRecoverable: true,
          dueDate: DateTime(2025, 3, 1),
        );
        summary = await overdue.summary(now: now);
        item = summary.exposures.single;
        expect(item.daysOverdue, 9);
        expect(item.agingBucket, AgingBucket.overdue0To30);
        expect(summary.totalOverduePaise, 40000);

        await transactions.update(
          id: id,
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 40000,
          paymentMode: PaymentMode.upi,
          date: txnDate,
          time: '10:00',
          isRecoverable: true,
          dueDate: DateTime(2025, 1, 10),
        );
        summary = await overdue.summary(now: now);
        expect(summary.exposures.single.agingBucket, AgingBucket.overdue31To60);

        await transactions.update(
          id: id,
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 40000,
          paymentMode: PaymentMode.upi,
          date: txnDate,
          time: '10:00',
          isRecoverable: true,
          dueDate: DateTime(2024, 12, 31),
        );
        summary = await overdue.summary(now: now);
        expect(summary.exposures.single.agingBucket, AgingBucket.overdue61Plus);
      },
    );

    test(
      'aging totals, entity roll-ups and dashboard/report summaries align',
      () async {
        final a = await entity(name: 'A');
        final b = await entity(name: 'B');
        await send(
          entityId: a,
          amountPaise: 30000,
          dueDate: DateTime(2025, 3, 1),
        );
        await send(
          entityId: a,
          amountPaise: 20000,
          dueDate: DateTime(2025, 2, 18),
        );
        await send(
          entityId: b,
          amountPaise: 50000,
          dueDate: DateTime(2025, 1, 31),
        );
        await send(
          entityId: b,
          amountPaise: 10000,
          dueDate: DateTime(2025, 4, 1),
        );

        final summary = await overdue.summary(now: now);
        expect(summary.aging.overdue0To30Paise, 50000);
        expect(summary.aging.overdue31To60Paise, 50000);
        expect(summary.aging.notDuePaise, 10000);
        expect(summary.totalOverduePaise, 100000);
        expect(summary.totalRecoverableOutstandingPaise, 110000);
        expect(summary.entities, hasLength(2));
        expect(
          summary.entities
              .singleWhere((item) => item.entityName == 'A')
              .overduePaise,
          50000,
        );

        final home = await dashboard.load(now: now);
        expect(home.totalOverduePaise, 100000);
        expect(home.totalRecoverableOutstandingPaise, 110000);
        expect(home.overdueTransactionCount, 3);
        expect(home.overdueEntityCount, 2);
        expect(home.upcomingDuePaise, 10000);

        final report = await reports.build(const ReportFilter(), now: now);
        expect(report.overdueSummary, isNotNull);
        expect(report.overdueSummary!.totalOverduePaise, 100000);
      },
    );

    test('filters and sorting produce the requested overdue slice', () async {
      final person = await entity(name: 'Asha');
      final business = await entity(
        name: 'Bharat Traders',
        type: EntityType.business,
      );
      await send(
        entityId: person,
        amountPaise: 25000,
        dueDate: DateTime(2025, 3, 9),
      );
      await send(
        entityId: business,
        amountPaise: 60000,
        dueDate: DateTime(2025, 2, 1),
      );
      await send(
        entityId: business,
        amountPaise: 15000,
        dueDate: DateTime(2025, 4, 1),
      );

      final overdueOnly = await overdue.build(
        filter: const OverdueFilter(dueFilter: OverdueDueFilter.overdue),
        now: now,
      );
      expect(overdueOnly.transactions, hasLength(2));

      final olderBucket = await overdue.build(
        filter: const OverdueFilter(agingBucket: AgingBucket.overdue31To60),
        now: now,
      );
      expect(olderBucket.transactions, hasLength(1));
      expect(olderBucket.transactions.single.outstandingPaise, 60000);

      final businessOnly = await overdue.build(
        filter: const OverdueFilter(
          entityType: EntityType.business,
          sort: OverdueSort.highestOutstanding,
        ),
        now: now,
      );
      expect(businessOnly.transactions, hasLength(2));
      expect(businessOnly.transactions.first.outstandingPaise, 60000);

      final ranged = await overdue.build(
        filter: OverdueFilter(
          dateFrom: DateTime(2025, 3, 1),
          dateTo: DateTime(2025, 3, 31),
        ),
        now: now,
      );
      expect(ranged.transactions, hasLength(1));
      expect(ranged.transactions.single.entityName, 'Asha');

      final amountRange = await overdue.build(
        filter: const OverdueFilter(
          minOutstandingPaise: 20000,
          maxOutstandingPaise: 30000,
        ),
        now: now,
      );
      expect(amountRange.transactions, hasLength(1));
      expect(amountRange.transactions.single.outstandingPaise, 25000);
    });
  });

  group('Migration and backup safety', () {
    test(
      'v4 database upgrades to v5 additively and keeps existing rows',
      () async {
        await AppDatabase.instance.close();
        final path = p.join(tempDir.path, AppConstants.databaseName);
        await deleteDatabase(path);
        final oldDb = await databaseFactory.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 4,
            onCreate: (db, version) async {
              await db.execute('''
              CREATE TABLE entities (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                type TEXT NOT NULL,
                name TEXT NOT NULL,
                phone TEXT,
                email TEXT,
                address TEXT,
                notes TEXT,
                opening_balance_paise INTEGER NOT NULL DEFAULT 0,
                opening_balance_type TEXT NOT NULL DEFAULT 'none',
                is_archived INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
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
                due_date TEXT,
                expected_return_date TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            },
          ),
        );
        await oldDb.insert('entities', {
          'type': 'person',
          'name': 'Migrated Entity',
          'opening_balance_paise': 75000,
          'opening_balance_type': 'get',
          'is_archived': 0,
          'created_at': now.toUtc().toIso8601String(),
          'updated_at': now.toUtc().toIso8601String(),
        });
        await oldDb.insert('transactions', {
          'entity_id': 1,
          'transaction_type': 'send',
          'amount_paise': 40000,
          'payment_mode': 'upi',
          'transaction_date': '2025-03-01',
          'transaction_time': '10:00',
          'is_recoverable': 1,
          'due_date': '2025-03-08',
          'created_at': now.toUtc().toIso8601String(),
          'updated_at': now.toUtc().toIso8601String(),
        });
        await oldDb.close();

        final migrated = await AppDatabase.instance.database;
        final row = (await migrated.query(
          'entities',
          where: 'id = ?',
          whereArgs: [1],
        )).single;
        expect(row['name'], 'Migrated Entity');
        expect(row['opening_balance_paise'], 75000);
        expect(row['credit_limit_paise'], isNull);

        final tx = (await migrated.query(
          'transactions',
          where: 'id = ?',
          whereArgs: [1],
        )).single;
        expect(tx['due_date'], '2025-03-08');

        final indexes = await migrated.query(
          'sqlite_master',
          where:
              "type = 'index' AND name IN ("
              "'idx_entities_credit_limit','idx_transactions_due_date',"
              "'idx_transactions_expected_return_date')",
        );
        expect(indexes, hasLength(3));

        await migrated.update(
          'entities',
          {'credit_limit_paise': 90000},
          where: 'id = ?',
          whereArgs: [1],
        );
        expect(
          (await migrated.query(
            'entities',
            where: 'id = ?',
            whereArgs: [1],
          )).single['credit_limit_paise'],
          90000,
        );
      },
    );

    test(
      'backup and restore preserve credit limits, dates and allocations',
      () async {
        final eid = await entity(name: 'Rahul', creditLimitPaise: 500000);
        final loan = await send(
          entityId: eid,
          amountPaise: 300000,
          dueDate: DateTime(2025, 3, 5),
          expectedReturnDate: DateTime(2025, 3, 1),
        );
        final repayment = await receive(entityId: eid, amountPaise: 100000);
        await settlement.allocate(
          recoverableTransactionId: loan,
          receiveTransactionId: repayment,
          amountPaise: 100000,
        );

        final bytes = await backup.createBackupBytes();
        final manifest = await backup.inspect(bytes);
        final counts = manifest['counts'] as Map;
        expect(counts['entities'], 1);
        expect(counts['transactions'], 2);
        expect(counts['receivableAllocations'], 1);

        await AppDatabase.instance.clearAllData();
        final result = await backup.restore(
          bytes: bytes,
          makeSafetyBackup: false,
        );
        expect(result.entities, 1);
        expect(result.transactions, 2);

        final restored = await entities.getLedger(eid);
        expect(restored, isNotNull);
        expect(restored!.entity.creditLimitPaise, 500000);
        expect(restored.recoverableOutstandingPaise, 200000);
        expect(restored.creditLimitStatus.hasLimit, isTrue);
        expect(restored.creditLimitStatus.isExceeded, isFalse);

        final summary = await overdue.summary(now: now);
        expect(summary.totalOverduePaise, 200000);
        expect(summary.exposures.single.daysOverdue, 5);
        expect(summary.exposures.single.allocatedPaise, 100000);
        expect(
          summary.entities.single.creditLimitStatus.availablePaise,
          300000,
        );
      },
    );
  });
}
