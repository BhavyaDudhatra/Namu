import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Integration tests against the real SQLite schema, using the FFI factory so
/// the same migrations, constraints and queries run in the test suite.
void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;

  final now = DateTime(2025, 1, 15, 10, 30);

  LedgerEntity rahul({
    String name = 'Rahul Sharma',
    String? phone = '9876543210',
    int opening = 0,
    OpeningBalanceType openingType = OpeningBalanceType.none,
  }) {
    return LedgerEntity(
      type: EntityType.person,
      name: name,
      phone: phone,
      openingBalancePaise: opening,
      openingBalanceType: openingType,
      createdAt: now,
      updatedAt: now,
    );
  }

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_db_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    // deleteDatabaseFile() recreates an empty, fully migrated database.
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Entity CRUD and balances', () {
    test('creates, searches and filters entities', () async {
      final rahulId = await entities.create(rahul());
      final amitId = await entities.create(
        LedgerEntity(
          type: EntityType.business,
          name: 'Amit Traders',
          phone: '9123456780',
          createdAt: now,
          updatedAt: now,
        ),
      );

      expect(rahulId, greaterThan(0));
      expect(amitId, greaterThan(0));

      final byName = await entities.getLedgers(search: 'rahul');
      expect(byName, hasLength(1));
      expect(byName.single.entity.displayName, 'Rahul Sharma');

      final byPhone = await entities.getLedgers(search: '9123');
      expect(byPhone, hasLength(1));
      expect(byPhone.single.entity.type, EntityType.business);

      final businesses = await entities.getLedgers(type: EntityType.business);
      expect(businesses, hasLength(1));

      final counts = await entities.activeCounts();
      expect(counts[EntityType.person], 1);
      expect(counts[EntityType.business], 1);
    });

    test('updates an entity and derives the balance exactly once', () async {
      final id = await entities.create(
        rahul(opening: 100000, openingType: OpeningBalanceType.get),
      );
      await transactions.create(
        entityId: id,
        type: TransactionType.send,
        amountPaise: 50000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '09:00',
        description: 'Advance paid',
      );
      await transactions.create(
        entityId: id,
        type: TransactionType.receive,
        amountPaise: 20000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '10:00',
        description: 'Cash received',
      );

      var ledger = await entities.getLedger(id);
      expect(ledger, isNotNull);
      // +1,00,000 opening + 50,000 sent - 20,000 received = +1,30,000.
      expect(ledger!.outstandingPaise, 130000);
      expect(ledger.status, BalanceStatus.toGet);
      expect(ledger.transactionCount, 2);

      await entities.update(
        LedgerEntity(
          id: id,
          type: EntityType.person,
          name: 'Rahul S.',
          phone: '9876543210',
          openingBalancePaise: 100000,
          openingBalanceType: OpeningBalanceType.get,
          createdAt: now,
          updatedAt: now.add(const Duration(minutes: 1)),
        ),
      );

      ledger = await entities.getLedger(id);
      expect(ledger!.entity.name, 'Rahul S.');
      expect(ledger.outstandingPaise, 130000);

      await entities.setArchived(id, true);
      final active = await entities.getLedgers(includeArchived: false);
      expect(active, isEmpty);
      final all = await entities.getLedgers();
      expect(all.single.entity.isArchived, isTrue);

      await entities.setArchived(id, false);
      expect(await entities.getLedgers(includeArchived: false), hasLength(1));
    });

    test('deletes empty entities but archives entities with history', () async {
      final emptyId = await entities.create(rahul(name: 'Empty Person'));
      expect(
        await entities.deleteOrArchive(emptyId),
        EntityDeleteResult.deleted,
      );
      expect(await entities.getLedger(emptyId), isNull);

      final busyId = await entities.create(rahul(name: 'Busy Person'));
      await transactions.create(
        entityId: busyId,
        type: TransactionType.send,
        amountPaise: 15000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '11:00',
      );
      expect(
        await entities.deleteOrArchive(busyId),
        EntityDeleteResult.archived,
      );
      final ledger = await entities.getLedger(busyId);
      expect(ledger, isNotNull);
      expect(ledger!.entity.isArchived, isTrue);
      expect(ledger.outstandingPaise, 15000);
    });
  });

  group('Transaction recalculation and persistence', () {
    test('edits and deletes immediately recalculate the balance', () async {
      final id = await entities.create(rahul());

      final sendId = await transactions.create(
        entityId: id,
        type: TransactionType.send,
        amountPaise: 50000,
        paymentMode: PaymentMode.bankTransfer,
        date: now,
        time: '09:15',
        description: 'Loan given',
        location: 'Pune',
      );
      final receiveId = await transactions.create(
        entityId: id,
        type: TransactionType.receive,
        amountPaise: 20000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '18:45',
      );

      expect((await entities.getLedger(id))!.outstandingPaise, 30000);

      await transactions.update(
        id: sendId,
        entityId: id,
        type: TransactionType.send,
        amountPaise: 70000,
        paymentMode: PaymentMode.bankTransfer,
        date: now,
        time: '09:15',
        description: 'Loan given (revised)',
      );
      expect((await entities.getLedger(id))!.outstandingPaise, 50000);

      await transactions.delete(receiveId);
      final ledger = await entities.getLedger(id);
      expect(ledger!.outstandingPaise, 70000);
      expect(ledger.transactionCount, 1);
      expect(ledger.status, BalanceStatus.toGet);

      final filtered = await transactions.query(
        TransactionFilter(entityId: id, query: 'revised'),
      );
      expect(filtered, hasLength(1));
      expect(filtered.single.amountPaise, 70000);
    });

    test('survives closing and reopening the database', () async {
      final id = await entities.create(rahul());
      await transactions.create(
        entityId: id,
        type: TransactionType.receive,
        amountPaise: 45000,
        paymentMode: PaymentMode.cheque,
        date: now,
        time: '12:00',
      );

      await AppDatabase.instance.close();

      final reopened = EntityRepository(
        AppDatabase.instance,
        ActivityLogRepository(AppDatabase.instance),
      );
      final ledger = await reopened.getLedger(id);
      expect(ledger, isNotNull);
      expect(ledger!.outstandingPaise, -45000);
      expect(ledger.status, BalanceStatus.toGive);
      expect(await transactions.count(), 1);
    });
  });

  group('Backup and restore', () {
    test('round-trips every table and reports counts', () async {
      final id = await entities.create(
        rahul(opening: 25000, openingType: OpeningBalanceType.give),
      );
      await transactions.create(
        entityId: id,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '08:30',
      );
      final db = await AppDatabase.instance.database;
      await db.insert('reminders', {
        'entity_id': id,
        'amount_paise': 50000,
        'due_date': '2025-02-01',
        'notes': 'Collect rent',
        'status': 'pending',
        'notification_id': 7,
        'created_at': now.toUtc().toIso8601String(),
      });

      final service = BackupService(AppDatabase.instance);
      final bytes = await service.createBackupBytes();
      expect(bytes, isNotEmpty);

      final manifest = await service.inspect(bytes);
      expect(manifest['format'], 'namu-backup');
      expect(manifest['formatVersion'], 1);
      final counts = manifest['counts'] as Map;
      expect(counts['entities'], 1);
      expect(counts['transactions'], 1);
      expect(counts['reminders'], 1);

      // Replace the live data with something else, then restore.
      await db.delete('reminders');
      await db.delete('transactions');
      await db.delete('entities');
      await entities.create(rahul(name: 'Temporary'));

      final result = await service.restore(
        bytes: bytes,
        makeSafetyBackup: false,
      );
      expect(result.entities, 1);
      expect(result.transactions, 1);
      expect(result.reminders, 1);

      final restored = await entities.getLedgers();
      expect(restored, hasLength(1));
      expect(restored.single.entity.name, 'Rahul Sharma');
      // -25,000 opening + 1,00,000 sent = +75,000.
      expect(restored.single.outstandingPaise, 75000);

      final restoredTransactions = await transactions.query(
        const TransactionFilter(),
      );
      expect(restoredTransactions, hasLength(1));
      expect(restoredTransactions.single.description, isNull);
      expect(await transactions.count(), 1);

      final reminders = await db.query('reminders');
      expect(reminders, hasLength(1));
      expect(reminders.single['notes'], 'Collect rent');
    });

    test('restores repayment allocations', () async {
      final id = await entities.create(rahul());
      final loan = await transactions.create(
        entityId: id,
        type: TransactionType.send,
        amountPaise: 200000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '09:00',
        isRecoverable: true,
      );
      final repayment = await transactions.create(
        entityId: id,
        type: TransactionType.receive,
        amountPaise: 50000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '10:00',
      );
      final settlement = SettlementRepository(AppDatabase.instance);
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: repayment,
        amountPaise: 50000,
      );

      final service = BackupService(AppDatabase.instance);
      final bytes = await service.createBackupBytes();
      final manifest = await service.inspect(bytes);
      final counts = manifest['counts'] as Map;
      expect(counts['receivableAllocations'], 1);

      await AppDatabase.instance.clearAllData();
      final clearedAllocations = await (await AppDatabase.instance.database)
          .query('receivable_allocations');
      expect(clearedAllocations, isEmpty);

      await service.restore(bytes: bytes, makeSafetyBackup: false);
      final restored = await settlement.allocationsForRecoverable(loan);
      expect(restored, hasLength(1));
      expect(restored.single.allocatedAmountPaise, 50000);
      final ledger = await entities.getLedger(id);
      expect(ledger!.allocatedRepaymentPaise, 50000);
      expect(ledger.recoverableOutstandingPaise, 150000);
    });

    test('rejects invalid archives and foreign files', () async {
      final service = BackupService(AppDatabase.instance);
      expect(
        () => service.restore(
          bytes: Uint8List.fromList([1, 2, 3, 4]),
          makeSafetyBackup: false,
        ),
        throwsA(isA<BackupException>()),
      );
    });
  });
}
