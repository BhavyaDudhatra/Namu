import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late SettlementRepository settlement;

  final now = DateTime(2025, 1, 15, 10, 30);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_settlement_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    settlement = SettlementRepository(AppDatabase.instance);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<int> entity() => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: 'Rahul',
      createdAt: now,
      updatedAt: now,
    ),
  );

  group('Partial settlement', () {
    test('multiple repayments against one recoverable send', () async {
      final eid = await entity();
      final loan = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 2000000,
        paymentMode: PaymentMode.upi,
        date: DateTime(2025, 1, 1),
        time: '10:00',
        isRecoverable: true,
      );
      final r1 = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 500000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 5),
        time: '10:00',
      );
      final r2 = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 300000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 6),
        time: '10:00',
      );
      final r3 = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 200000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 7),
        time: '10:00',
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: r1,
        amountPaise: 500000,
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: r2,
        amountPaise: 300000,
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: r3,
        amountPaise: 200000,
      );

      final summary = await settlement.summaryForRecoverable(loan);
      expect(summary.originalPaise, 2000000);
      expect(summary.allocatedPaise, 1000000);
      expect(summary.remainingPaise, 1000000);
      expect(summary.isSettled, isFalse);
      expect(summary.allocations, hasLength(3));
    });

    test('FIFO allocates oldest loan first', () async {
      final eid = await entity();
      final loanA = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 1000000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 1),
        time: '10:00',
        isRecoverable: true,
      );
      final loanB = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 1500000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 2),
        time: '10:00',
        isRecoverable: true,
      );
      final receive = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 1200000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 10),
        time: '10:00',
      );

      final ids = await settlement.allocateFifo(receiveTransactionId: receive);
      expect(ids, hasLength(2));
      expect((await settlement.summaryForRecoverable(loanA)).remainingPaise, 0);
      expect(
        (await settlement.summaryForRecoverable(loanB)).remainingPaise,
        1300000,
      );
    });

    test('non-recoverable send cannot receive allocations', () async {
      final eid = await entity();
      final gift = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 500000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 1),
        time: '10:00',
        isRecoverable: false,
      );
      final receive = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 500000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 2),
        time: '10:00',
      );
      expect(
        () => settlement.allocate(
          recoverableTransactionId: gift,
          receiveTransactionId: receive,
          amountPaise: 100000,
        ),
        throwsA(isA<SettlementException>()),
      );
    });

    test(
      'editing a loan down trims allocations; deleting removes them',
      () async {
        final eid = await entity();
        final loan = await transactions.create(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 1000000,
          paymentMode: PaymentMode.cash,
          date: DateTime(2025, 1, 1),
          time: '10:00',
          isRecoverable: true,
        );
        final receive = await transactions.create(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 1000000,
          paymentMode: PaymentMode.cash,
          date: DateTime(2025, 1, 2),
          time: '10:00',
        );
        await settlement.allocate(
          recoverableTransactionId: loan,
          receiveTransactionId: receive,
          amountPaise: 1000000,
        );
        expect(
          (await settlement.summaryForRecoverable(loan)).remainingPaise,
          0,
        );

        await transactions.update(
          id: loan,
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 600000,
          paymentMode: PaymentMode.cash,
          date: DateTime(2025, 1, 1),
          time: '10:00',
          isRecoverable: true,
        );
        expect(
          (await settlement.summaryForRecoverable(loan)).allocatedPaise,
          600000,
        );
        expect(
          (await settlement.summaryForRecoverable(loan)).remainingPaise,
          0,
        );

        await transactions.delete(receive);
        expect(
          (await settlement.summaryForRecoverable(loan)).allocatedPaise,
          0,
        );
      },
    );

    test('changing transaction type removes invalid allocations', () async {
      final eid = await entity();
      final first = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 1),
        time: '10:00',
        isRecoverable: true,
      );
      final second = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 50000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 2),
        time: '10:00',
      );
      await settlement.allocate(
        recoverableTransactionId: first,
        receiveTransactionId: second,
        amountPaise: 50000,
      );
      expect(
        (await settlement.summaryForRecoverable(first)).allocatedPaise,
        50000,
      );

      await transactions.update(
        id: first,
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 100000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 1),
        time: '10:00',
      );
      expect(await settlement.allocationsForReceive(first), isEmpty);
      expect(await settlement.allocationsForReceive(second), isEmpty);
    });

    test('rejects allocation beyond due or unallocated receive', () async {
      final eid = await entity();
      final loan = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 1),
        time: '10:00',
        isRecoverable: true,
      );
      final receive = await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 150000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 1, 2),
        time: '10:00',
      );
      expect(
        () => settlement.allocate(
          recoverableTransactionId: loan,
          receiveTransactionId: receive,
          amountPaise: 100001,
        ),
        throwsA(isA<SettlementException>()),
      );
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: receive,
        amountPaise: 100000,
      );
      final fifoIds = await settlement.allocateFifo(
        receiveTransactionId: receive,
      );
      expect(fifoIds, isEmpty);
      expect(await settlement.unallocatedReceive(receive), 50000);
    });

    test(
      'entity ledger reports net balance and recoverable due separately',
      () async {
        final eid = await entity();
        final loan = await transactions.create(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 2000000,
          paymentMode: PaymentMode.upi,
          date: DateTime(2025, 1, 1),
          time: '10:00',
          isRecoverable: true,
        );
        await transactions.create(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 500000,
          paymentMode: PaymentMode.cash,
          date: DateTime(2025, 1, 2),
          time: '10:00',
          isRecoverable: false,
        );
        final repayment = await transactions.create(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 500000,
          paymentMode: PaymentMode.cash,
          date: DateTime(2025, 1, 3),
          time: '10:00',
        );
        await transactions.create(
          entityId: eid,
          type: TransactionType.receive,
          amountPaise: 200000,
          paymentMode: PaymentMode.cash,
          date: DateTime(2025, 1, 4),
          time: '10:00',
        );
        await settlement.allocate(
          recoverableTransactionId: loan,
          receiveTransactionId: repayment,
          amountPaise: 500000,
        );

        final ledger = await entities.getLedger(eid);
        expect(ledger, isNotNull);
        expect(ledger!.totalSentPaise, 2500000);
        expect(ledger.recoverableSentPaise, 2000000);
        expect(ledger.nonRecoverableSentPaise, 500000);
        expect(ledger.totalReceivedPaise, 700000);
        expect(ledger.allocatedRepaymentPaise, 500000);
        expect(ledger.netBalancePaise, 1300000); // 2000000 - 700000
        expect(ledger.recoverableOutstandingPaise, 1500000); // 2000000 - 500000
        expect(ledger.unallocatedReceivedPaise, 200000);
      },
    );
  });
}
