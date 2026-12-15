import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/core/services/excel_export_service.dart';
import 'package:namu/core/services/excel_import_service.dart';
import 'package:namu/core/services/finance_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/dashboard/data/dashboard_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/reports/data/overdue_repository.dart';
import 'package:namu/features/reports/data/report_repository.dart';
import 'package:namu/features/transactions/data/recurring_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/template_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:namu/shared/models/overdue.dart';
import 'package:namu/shared/models/transaction_template.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late SettlementRepository settlement;
  late OverdueRepository overdue;
  final finance = FinanceService.instance;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_obligations_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    settlement = SettlementRepository(AppDatabase.instance, activity);
    overdue = OverdueRepository(AppDatabase.instance, settlement);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<int> addEntity(String name) => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: name,
      createdAt: now,
      updatedAt: now,
    ),
  );

  Future<int> addTx({
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    bool isRecoverable = true,
    bool isRepayable = false,
    DateTime? dueDate,
    DateTime? expectedReturnDate,
    DateTime? date,
    String? description,
  }) {
    return transactions.create(
      entityId: entityId,
      type: type,
      amountPaise: amountPaise,
      paymentMode: PaymentMode.upi,
      date: date ?? now,
      time: '10:00',
      description: description,
      isRecoverable: isRecoverable,
      isRepayable: isRepayable,
      dueDate: dueDate,
      expectedReturnDate: expectedReturnDate,
    );
  }

  group('FinanceService obligation arithmetic', () {
    test('payable/receivable principal and net obligation are exact', () {
      expect(
        finance.payableOutstandingPaise(
          repayableReceivedPaise: 1000001,
          allocatedPayableRepaymentPaise: 300001,
        ),
        700000,
      );
      expect(
        finance.payableOutstandingPaise(
          repayableReceivedPaise: 100,
          allocatedPayableRepaymentPaise: 250,
        ),
        0,
      );
      expect(
        finance.recoverablePrincipalOutstandingPaise(
          recoverableSentPaise: 2000000,
          allocatedRepaymentPaise: 500000,
        ),
        1500000,
      );
      expect(
        finance.netObligationPaise(
          signedOpeningBalancePaise: -100000,
          recoverableSentPaise: 2000000,
          allocatedRepaymentPaise: 500000,
          repayableReceivedPaise: 1000000,
          allocatedPayableRepaymentPaise: 300000,
        ),
        700000,
      );
      expect(
        finance.netBalancePaise(
          signedOpeningBalancePaise: 0,
          recoverableSentPaise: 2000000,
          totalReceivedPaise: 1700000,
          allocatedPayableRepaymentPaise: 300000,
        ),
        600000,
      );
      // Borrowed receives are not "unallocated receipts".
      expect(
        finance.unallocatedReceivedPaise(
          totalReceivedPaise: 1700000,
          allocatedRepaymentPaise: 500000,
          repayableReceivedPaise: 1000000,
        ),
        200000,
      );
      expect(
        finance.nonRepayableReceivedPaise(
          totalReceivedPaise: 1700000,
          repayableReceivedPaise: 1000000,
        ),
        700000,
      );
    });
  });

  group('Payable settlement', () {
    test('partial, multiple and full repayment of borrowing', () async {
      final eid = await addEntity('Rahul');
      final borrow = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 1000001,
        isRepayable: true,
        date: DateTime(2025, 3, 1),
      );
      final r1 = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 300001,
        isRecoverable: false,
      );
      final r2 = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 300000,
        isRecoverable: false,
      );
      final r3 = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 400000,
        isRecoverable: false,
      );

      await settlement.allocatePayable(
        payableTransactionId: borrow,
        repaymentTransactionId: r1,
        amountPaise: 300001,
      );
      await settlement.allocatePayable(
        payableTransactionId: borrow,
        repaymentTransactionId: r2,
        amountPaise: 300000,
      );
      var summary = await settlement.summaryForPayable(borrow);
      expect(summary.originalPaise, 1000001);
      expect(summary.allocatedPaise, 600001);
      expect(summary.remainingPaise, 400000);
      expect(summary.isSettled, isFalse);

      await settlement.allocatePayable(
        payableTransactionId: borrow,
        repaymentTransactionId: r3,
        amountPaise: 400000,
      );
      summary = await settlement.summaryForPayable(borrow);
      expect(summary.remainingPaise, 0);
      expect(summary.isSettled, isTrue);
      expect(summary.allocations, hasLength(3));
      // Repayment sends are not receivable principal.
      final ledger = await entities.getLedger(eid);
      expect(ledger!.recoverableSentPaise, 0);
      expect(ledger.payableOutstandingPaise, 0);
    });

    test('FIFO repays oldest borrowing first', () async {
      final eid = await addEntity('Rahul');
      final older = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 1000000,
        isRepayable: true,
        date: DateTime(2025, 2, 1),
      );
      final newer = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 1500000,
        isRepayable: true,
        date: DateTime(2025, 2, 5),
      );
      final repayment = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 1200000,
        isRecoverable: false,
      );

      final ids = await settlement.allocatePayableFifo(
        repaymentTransactionId: repayment,
      );
      expect(ids, hasLength(2));
      expect((await settlement.summaryForPayable(older)).remainingPaise, 0);
      expect(
        (await settlement.summaryForPayable(newer)).remainingPaise,
        1300000,
      );
    });

    test(
      'manual allocation can be reversed without touching transactions',
      () async {
        final eid = await addEntity('Rahul');
        final borrow = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 500000,
          isRepayable: true,
        );
        final repayment = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 500000,
          isRecoverable: false,
        );
        final id = await settlement.allocatePayable(
          payableTransactionId: borrow,
          repaymentTransactionId: repayment,
          amountPaise: 200000,
        );
        expect(
          (await settlement.summaryForPayable(borrow)).remainingPaise,
          300000,
        );

        await settlement.deletePayableAllocation(id);
        final summary = await settlement.summaryForPayable(borrow);
        expect(summary.allocatedPaise, 0);
        expect(summary.remainingPaise, 500000);
        expect(await settlement.allocationsForPayable(borrow), isEmpty);
        expect(await transactions.getById(borrow), isNotNull);
        expect(await transactions.getById(repayment), isNotNull);
      },
    );

    test(
      'rejects over-allocation, entity mismatch and wrong obligation kinds',
      () async {
        final eid = await addEntity('Rahul');
        final other = await addEntity('Meera');
        final borrow = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 100000,
          isRepayable: true,
        );
        final ordinary = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 100000,
        );
        final repayment = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 100000,
          isRecoverable: false,
        );
        final recoverableSend = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 100000,
        );
        final foreignRepayment = await addTx(
          entityId: other,
          type: TransactionType.send,
          amountPaise: 100000,
          isRecoverable: false,
        );

        expect(
          () => settlement.allocatePayable(
            payableTransactionId: borrow,
            repaymentTransactionId: repayment,
            amountPaise: 100001,
          ),
          throwsA(isA<SettlementException>()),
        );
        expect(
          () => settlement.allocatePayable(
            payableTransactionId: ordinary,
            repaymentTransactionId: repayment,
            amountPaise: 1000,
          ),
          throwsA(isA<SettlementException>()),
        );
        expect(
          () => settlement.allocatePayable(
            payableTransactionId: borrow,
            repaymentTransactionId: recoverableSend,
            amountPaise: 1000,
          ),
          throwsA(isA<SettlementException>()),
        );
        expect(
          () => settlement.allocatePayable(
            payableTransactionId: borrow,
            repaymentTransactionId: foreignRepayment,
            amountPaise: 1000,
          ),
          throwsA(isA<SettlementException>()),
        );
        // Borrowed money cannot also settle a receivable.
        expect(
          () => settlement.allocate(
            recoverableTransactionId: recoverableSend,
            receiveTransactionId: borrow,
            amountPaise: 1000,
          ),
          throwsA(isA<SettlementException>()),
        );
        // Exhausting the repayment send blocks further allocation from it.
        await settlement.allocatePayable(
          payableTransactionId: borrow,
          repaymentTransactionId: repayment,
          amountPaise: 100000,
        );
        final secondBorrow = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 100000,
          isRepayable: true,
        );
        expect(
          () => settlement.allocatePayable(
            payableTransactionId: secondBorrow,
            repaymentTransactionId: repayment,
            amountPaise: 1,
          ),
          throwsA(isA<SettlementException>()),
        );
      },
    );

    test(
      'editing amounts/flags and deleting trim or remove payable links',
      () async {
        final eid = await addEntity('Rahul');
        final borrow = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 1000000,
          isRepayable: true,
          dueDate: DateTime(2025, 4, 1),
        );
        final repayment = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 1000000,
          isRecoverable: false,
        );
        await settlement.allocatePayable(
          payableTransactionId: borrow,
          repaymentTransactionId: repayment,
          amountPaise: 1000000,
        );

        // Reduce the repayment: allocation is trimmed newest-first.
        await transactions.update(
          id: repayment,
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 600000,
          paymentMode: PaymentMode.upi,
          date: now,
          time: '10:00',
          isRecoverable: false,
        );
        var summary = await settlement.summaryForPayable(borrow);
        expect(summary.allocatedPaise, 600000);
        expect(summary.remainingPaise, 400000);

        // Marking the receive non-repayable removes payable allocations.
        await transactions.update(
          id: borrow,
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 1000000,
          paymentMode: PaymentMode.upi,
          date: now,
          time: '10:00',
          isRepayable: false,
        );
        summary = await settlement.summaryForPayable(borrow);
        expect(summary.allocatedPaise, 0);
        expect(
          await settlement.allocationsForRepaymentSend(repayment),
          isEmpty,
        );

        // Deleting a linked repayment cascades its allocations away.
        await transactions.update(
          id: borrow,
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 1000000,
          paymentMode: PaymentMode.upi,
          date: now,
          time: '10:00',
          isRepayable: true,
          dueDate: DateTime(2025, 4, 1),
        );
        await settlement.allocatePayable(
          payableTransactionId: borrow,
          repaymentTransactionId: repayment,
          amountPaise: 600000,
        );
        await transactions.delete(repayment);
        expect((await settlement.summaryForPayable(borrow)).allocatedPaise, 0);
      },
    );
  });

  group('Entity ledger and filters', () {
    test(
      'separates ordinary totals, net balance, receivables and payables',
      () async {
        final eid = await addEntity('Rahul');
        final loan = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 2000000,
        );
        await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 400000,
          isRecoverable: false,
        );
        final collection = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 500000,
        );
        await settlement.allocate(
          recoverableTransactionId: loan,
          receiveTransactionId: collection,
          amountPaise: 500000,
        );
        final borrow = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 1000000,
          isRepayable: true,
        );
        final repayment = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 300000,
          isRecoverable: false,
        );
        await settlement.allocatePayable(
          payableTransactionId: borrow,
          repaymentTransactionId: repayment,
          amountPaise: 300000,
        );
        await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 200000,
        );

        final ledger = await entities.getLedger(eid);
        expect(ledger, isNotNull);
        expect(ledger!.totalSentPaise, 2700000);
        expect(ledger.recoverableSentPaise, 2000000);
        expect(ledger.nonRecoverableSentPaise, 700000);
        expect(ledger.totalReceivedPaise, 1700000);
        expect(ledger.repayableReceivedPaise, 1000000);
        expect(ledger.nonRepayableReceivedPaise, 700000);
        expect(ledger.allocatedRepaymentPaise, 500000);
        expect(ledger.allocatedPayableRepaymentPaise, 300000);
        expect(ledger.recoverablePrincipalOutstandingPaise, 1500000);
        expect(ledger.payableOutstandingPaise, 700000);
        expect(ledger.netObligationPaise, 800000);
        expect(ledger.netBalancePaise, 600000);
        expect(ledger.unallocatedReceivedPaise, 200000);
        expect(ledger.unallocatedRepaymentSentPaise, 400000);
      },
    );

    test('obligation filters and search match explicit labels', () async {
      final eid = await addEntity('Rahul');
      final recoverable = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
      );
      final gift = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 200000,
        isRecoverable: false,
      );
      final borrow = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 300000,
        isRepayable: true,
      );
      final income = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 400000,
      );

      Future<List<int>> ids(ObligationFilter obligation) async {
        final rows = await transactions.query(
          TransactionFilter(obligation: obligation),
        );
        return rows.map((r) => r.id).toList();
      }

      expect(await ids(ObligationFilter.recoverable), [recoverable]);
      expect(await ids(ObligationFilter.nonRecoverable), [gift]);
      expect(await ids(ObligationFilter.repayable), [borrow]);
      expect(await ids(ObligationFilter.nonRepayable), [income]);

      final searched = await transactions.query(
        const TransactionFilter(query: 'borrowed payable'),
      );
      expect(searched.map((r) => r.id), [borrow]);

      final stored = await transactions.getById(borrow);
      expect(stored!.isPayablePrincipal, isTrue);
      expect(stored.obligationLabel, 'Repayable');
      final storedIncome = await transactions.getById(income);
      expect(storedIncome!.obligationLabel, 'Non-repayable');
      expect(storedIncome.isPayablePrincipal, isFalse);
    });
  });

  group('Overdue both directions', () {
    test('receivable and payable exposures, aging and summaries', () async {
      final eid = await addEntity('Rahul');
      final loan = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        dueDate: DateTime(2025, 1, 1),
        date: DateTime(2024, 12, 20),
      );
      final borrow = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 80000,
        isRepayable: true,
        dueDate: DateTime(2025, 3, 5),
        date: DateTime(2025, 2, 20),
      );
      // Non-obligations never become exposures.
      await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 50000,
        isRecoverable: false,
        dueDate: DateTime(2025, 1, 1),
      );
      await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 50000,
        dueDate: DateTime(2025, 1, 1),
      );

      final receivables = await overdue.exposures(now: now);
      expect(receivables.map((e) => e.id), [loan]);
      expect(receivables.single.agingBucket, AgingBucket.overdue61Plus);

      final payables = await overdue.payableExposures(now: now);
      expect(payables.map((e) => e.id), [borrow]);
      expect(payables.single.direction, ObligationDirection.payable);
      expect(payables.single.agingBucket, AgingBucket.overdue0To30);
      expect(payables.single.daysOverdue, 5);

      final summary = await overdue.summary(now: now);
      expect(summary.totalRecoverableOutstandingPaise, 100000);
      expect(summary.totalPayableOutstandingPaise, 80000);
      expect(summary.receivableOverduePaise, 100000);
      expect(summary.payableOverduePaise, 80000);
      expect(summary.totalOverduePaise, 180000);
      expect(summary.entities.single.receivableOutstandingPaise, 100000);
      expect(summary.entities.single.payableOutstandingPaise, 80000);

      final filtered = await overdue.build(
        filter: const OverdueFilter(direction: ObligationDirection.payable),
        now: now,
      );
      expect(filtered.transactions.map((e) => e.id), [borrow]);
      expect(filtered.summary.exposures, hasLength(2));
    });
  });

  group('Dashboard and reports', () {
    test('both-direction totals use allocation-aware principals', () async {
      final eid = await addEntity('Rahul');
      final loan = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        dueDate: DateTime(2025, 3, 1),
      );
      final collection = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 30000,
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: collection,
        amountPaise: 30000,
      );
      final borrow = await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 80000,
        isRepayable: true,
        dueDate: DateTime(2025, 3, 5),
      );
      final repayment = await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 25000,
        isRecoverable: false,
      );
      await settlement.allocatePayable(
        payableTransactionId: borrow,
        repaymentTransactionId: repayment,
        amountPaise: 25000,
      );

      final dashboard = DashboardRepository(
        AppDatabase.instance,
        entities,
        transactions,
        overdue,
      );
      final home = await dashboard.load(now: now);
      expect(home.totalRecoverableOutstandingPaise, 70000);
      expect(home.totalPayableOutstandingPaise, 55000);
      expect(home.totalOverduePaise, 70000);
      expect(home.totalPayableOverduePaise, 55000);

      final report = await ReportRepository(
        entities,
        transactions,
        overdue,
      ).build(const ReportFilter(preset: ReportDatePreset.allTime), now: now);
      expect(report.totalReceivablesPaise, 70000);
      expect(report.totalPayablesPaise, 55000);
      expect(report.receivables.single.entity.id, eid);
      expect(report.payables.single.entity.id, eid);
    });
  });

  group('Templates, recurring and Quick Repeat draft', () {
    test('repayable flag is carried without financial links', () async {
      final eid = await addEntity('Rahul');
      final templates = TemplateRepository(
        AppDatabase.instance,
        transactions,
        activity,
      );
      final templateId = await templates.create(
        name: 'Borrow from Rahul',
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 250000,
        paymentModeKey: 'upi',
        isRepayable: true,
        dueDate: DateTime(2025, 4, 1),
      );
      final template = await templates.getById(templateId);
      expect(template!.isRepayable, isTrue);

      final txId = await templates.createTransactionFromTemplate(templateId);
      final tx = await transactions.getById(txId);
      expect(tx!.isRepayable, isTrue);
      expect(tx.isPayablePrincipal, isTrue);

      final fromTxId = await templates.createFromTransaction(tx);
      final fromTx = await templates.getById(fromTxId);
      expect(fromTx!.isRepayable, isTrue);

      final draft = TransactionDraft.fromTransaction(tx);
      expect(draft.isRepayable, isTrue);
      expect(draft.type, TransactionType.receive);
    });

    test(
      'recurring repayable receive generates a payable transaction',
      () async {
        final eid = await addEntity('Rahul');
        final recur = RecurringRepository(
          AppDatabase.instance,
          transactions,
          activity,
        );
        await recur.create(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 50000,
          paymentModeKey: 'upi',
          frequency: RecurrenceFrequency.monthly,
          interval: 1,
          startDate: DateTime(2025, 3, 1),
          nextDueDate: DateTime(2025, 3, 1),
          autoCreate: true,
          isRepayable: true,
        );
        final generated = await recur.processDue(today: DateTime(2025, 3, 1));
        expect(generated, 1);
        final rows = await transactions.query(const TransactionFilter());
        expect(rows.single.isRepayable, isTrue);
        expect(rows.single.isPayablePrincipal, isTrue);
      },
    );
  });

  group('Migration and backup', () {
    test(
      'v9 migrates to v10 additively; old receives stay non-repayable',
      () async {
        await AppDatabase.instance.close();
        final path = p.join(
          await databaseFactory.getDatabasesPath(),
          AppConstants.databaseName,
        );
        await databaseFactory.deleteDatabase(path);
        final raw = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 9,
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
                due_date TEXT,
                expected_return_date TEXT,
                category_id INTEGER,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
              await db.execute('''
              CREATE TABLE transaction_templates (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                entity_id INTEGER NOT NULL,
                transaction_type TEXT NOT NULL,
                amount_paise INTEGER NOT NULL,
                payment_mode TEXT NOT NULL,
                transaction_time TEXT NOT NULL DEFAULT '09:00',
                description TEXT,
                location TEXT,
                is_recoverable INTEGER NOT NULL DEFAULT 1,
                due_date TEXT,
                expected_return_date TEXT,
                category_id INTEGER,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
              await db.execute('''
              CREATE TABLE recurring_rules (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                entity_id INTEGER NOT NULL
              )
            ''');
              await db.insert('transactions', {
                'entity_id': 1,
                'transaction_type': 'receive',
                'amount_paise': 500000,
                'payment_mode': 'upi',
                'transaction_date': '2025-01-01',
                'transaction_time': '10:00',
                'is_recoverable': 1,
                'created_at': '2025-01-01T00:00:00.000Z',
                'updated_at': '2025-01-01T00:00:00.000Z',
              });
            },
          ),
        );
        await raw.close();

        final db = await AppDatabase.instance.database;
        final columns = await db.rawQuery('PRAGMA table_info(transactions)');
        expect(columns.map((row) => row['name']), contains('is_repayable'));
        final rows = await db.query('transactions');
        expect(rows.single['amount_paise'], 500000);
        expect(rows.single['is_repayable'], 0);
        final tables = (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table'",
        )).map((row) => row['name'] as String).toSet();
        expect(tables.contains('payable_allocations'), isTrue);
        final indexes = (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'index'",
        )).map((row) => row['name'] as String).toSet();
        expect(indexes.contains('idx_payable_alloc_payable'), isTrue);
        expect(indexes.contains('idx_payable_alloc_repayment'), isTrue);
        expect(indexes.contains('idx_transactions_repayable'), isTrue);
      },
    );

    test(
      'backup/restore preserves obligations and accepts older backups',
      () async {
        final eid = await addEntity('Rahul');
        final borrow = await addTx(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 1000000,
          isRepayable: true,
          dueDate: DateTime(2025, 4, 1),
        );
        final repayment = await addTx(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 400000,
          isRecoverable: false,
        );
        await settlement.allocatePayable(
          payableTransactionId: borrow,
          repaymentTransactionId: repayment,
          amountPaise: 400000,
        );

        final service = BackupService(AppDatabase.instance);
        final bytes = await service.createBackupBytes();
        final inspected = await service.inspect(bytes);
        final counts = inspected['counts'] as Map;
        expect(counts['payableAllocations'], 1);

        await AppDatabase.instance.deleteDatabaseFile();
        final restored = await service.restore(
          bytes: bytes,
          makeSafetyBackup: false,
        );
        expect(restored.payableAllocations, 1);
        final restoredBorrow = await transactions.getById(borrow);
        expect(restoredBorrow!.isRepayable, isTrue);
        expect(
          (await settlement.summaryForPayable(borrow)).remainingPaise,
          600000,
        );

        // Older backup: no payable table and no is_repayable values.
        final legacy = _legacyBackupBytes(bytes);
        await AppDatabase.instance.deleteDatabaseFile();
        final legacyResult = await service.restore(
          bytes: legacy,
          makeSafetyBackup: false,
        );
        expect(legacyResult.payableAllocations, 0);
        expect(legacyResult.transactions, 2);
        final legacyBorrow = await transactions.getById(borrow);
        expect(legacyBorrow, isNotNull);
        expect(legacyBorrow!.isRepayable, isFalse);
        expect(legacyBorrow.isPayablePrincipal, isFalse);
      },
    );
  });

  group('Excel round-trip', () {
    test('export/import preserves obligation flags and due dates', () async {
      final eid = await addEntity('Rahul');
      await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        dueDate: DateTime(2025, 4, 1),
        date: DateTime(2025, 3, 1),
        description: 'Loan out',
      );
      await addTx(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 20000,
        isRecoverable: false,
        date: DateTime(2025, 3, 1),
        description: 'Gift',
      );
      await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 300000,
        isRepayable: true,
        dueDate: DateTime(2025, 5, 1),
        expectedReturnDate: DateTime(2025, 4, 15),
        date: DateTime(2025, 3, 2),
        description: 'Borrowed',
      );
      await addTx(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 40000,
        date: DateTime(2025, 3, 2),
        description: 'Income',
      );

      final rows = await transactions.query(
        const TransactionFilter(sort: TransactionSort.oldest),
      );
      final bytes = ExcelExportService.buildTransactionsWorkbook(
        transactions: rows,
      );

      await AppDatabase.instance.clearAllData();
      final importer = ExcelImportService(entities, transactions);
      final result = await importer.import(bytes);
      expect(result.failed, 0, reason: result.messages.join('\n'));
      expect(result.imported, 4);

      final imported = await transactions.query(
        const TransactionFilter(sort: TransactionSort.oldest),
      );
      final loan = imported.firstWhere((t) => t.description == 'Loan out');
      expect(loan.isRecoverable, isTrue);
      expect(loan.dueDate, DateTime(2025, 4, 1));
      final gift = imported.firstWhere((t) => t.description == 'Gift');
      expect(gift.isRecoverable, isFalse);
      final borrowed = imported.firstWhere((t) => t.description == 'Borrowed');
      expect(borrowed.isRepayable, isTrue);
      expect(borrowed.dueDate, DateTime(2025, 5, 1));
      expect(borrowed.expectedReturnDate, DateTime(2025, 4, 15));
      final income = imported.firstWhere((t) => t.description == 'Income');
      expect(income.isRepayable, isFalse);
    });
  });
}

Uint8List _legacyBackupBytes(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final database = _readArchiveMap(archive, 'database.json');
  final tables = database['tables'] as Map;
  tables.remove('payable_allocations');
  for (final row in (tables['transactions'] as List).cast<Map>()) {
    row.remove('is_repayable');
  }
  database['databaseVersion'] = 9;
  _writeArchiveMap(archive, 'database.json', database);

  final manifest = _readArchiveMap(archive, 'manifest.json');
  manifest['databaseVersion'] = 9;
  (manifest['counts'] as Map).remove('payableAllocations');
  _writeArchiveMap(archive, 'manifest.json', manifest);
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

Map<String, Object?> _readArchiveMap(Archive archive, String name) {
  final file = archive.files.firstWhere((item) => item.name == name);
  final decoded = jsonDecode(utf8.decode(file.content as List<int>));
  return (decoded as Map).map((key, value) => MapEntry(key.toString(), value));
}

void _writeArchiveMap(
  Archive archive,
  String name,
  Map<String, Object?> value,
) {
  final existing = archive.files
      .where((item) => item.name == name)
      .toList(growable: false);
  if (existing.isEmpty) return;
  final bytes = utf8.encode(jsonEncode(value));
  final replacement = ArchiveFile(name, bytes.length, bytes);
  replacement.compress = existing.first.compress;
  archive.addFile(replacement);
}
