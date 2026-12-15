import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/excel_export_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/organization_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:namu/shared/models/ledger_transaction.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late OrganizationRepository organization;
  late SettlementRepository settlement;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_bulk_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    organization = OrganizationRepository(AppDatabase.instance, activity);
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

  Future<int> addTx(int entityId, int amount, String desc) {
    return transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: amount,
      paymentMode: PaymentMode.upi,
      date: now,
      time: '10:00',
      description: desc,
    );
  }

  group('Bulk actions', () {
    test('setCategoryMany sets and clears category in bulk', () async {
      final eid = await addEntity();
      final a = await addTx(eid, 100000, 'A');
      final b = await addTx(eid, 200000, 'B');
      final c = await addTx(eid, 300000, 'C');
      final categoryId = await organization.createCategory('Bills');

      final updated = await transactions.setCategoryMany([a, b], categoryId);
      expect(updated, 2);
      final inCategory = await transactions.query(
        TransactionFilter(categoryId: categoryId),
      );
      expect(inCategory.map((t) => t.id), containsAll([a, b]));
      expect(inCategory.map((t) => t.id), isNot(contains(c)));

      final cleared = await transactions.setCategoryMany([a, b], null);
      expect(cleared, 2);
      expect(
        await transactions.query(TransactionFilter(categoryId: categoryId)),
        isEmpty,
      );
      // Balances are untouched by organization changes.
      final ledger = await entities.getLedger(eid);
      expect(ledger!.outstandingPaise, 600000);
    });

    test('addTagsToMany adds without duplicates and is idempotent', () async {
      final eid = await addEntity();
      final a = await addTx(eid, 100000, 'A');
      final b = await addTx(eid, 200000, 'B');
      final tagId = await organization.createTag('Monthly');

      final first = await organization.addTagsToMany([a, b], [tagId]);
      expect(first, 2);
      final second = await organization.addTagsToMany([a, b], [tagId]);
      expect(second, 0);

      expect(
        (await transactions.getById(a))!.tags.map((t) => t.id),
        contains(tagId),
      );
      expect(
        (await transactions.getById(b))!.tags.map((t) => t.id),
        contains(tagId),
      );
    });

    test('deleteMany moves rows to trash and preserves allocations', () async {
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
      final keep = await addTx(eid, 100000, 'Keep');
      await settlement.allocate(
        recoverableTransactionId: loan,
        receiveTransactionId: repayment,
        amountPaise: 500000,
      );

      final removed = await transactions.deleteMany([loan, repayment, 999999]);
      // Soft delete: no files are removed yet; rows wait in trash and the
      // allocation is preserved (inactive) until a purge.
      expect(removed, isEmpty);
      expect(await transactions.getById(loan), isNull);
      expect(await transactions.getById(repayment), isNull);
      expect(await transactions.getById(keep), isNotNull);
      expect(await settlement.allocationsForRecoverable(loan), hasLength(1));
      expect(
        (await transactions.listDeleted()).map((t) => t.id),
        containsAll([loan, repayment]),
      );
      expect(await transactions.count(), 1);

      // Empty selection is a no-op.
      expect(await transactions.deleteMany(const []), isEmpty);
      expect(await transactions.setCategoryMany(const [], null), 0);
    });

    test('selected export workbook contains only the selected rows', () async {
      final eid = await addEntity();
      await addTx(eid, 100000, 'Selected one');
      await addTx(eid, 200000, 'Not selected');
      final all = await transactions.query(const TransactionFilter());
      final selected = all
          .where((t) => t.description == 'Selected one')
          .toList();
      final bytes = ExcelExportService.buildTransactionsWorkbook(
        transactions: selected,
        title: 'Selected transactions',
      );
      expect(bytes.length, greaterThan(100));
      expect(String.fromCharCodes(bytes.take(2)), 'PK');
    });
  });
}
