import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/csv_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/template_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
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
    tempDir = await Directory.systemTemp.createTemp('namu_merge_test_');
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

  Future<int> addEntity(
    String name, {
    String? phone,
    List<String> phones = const [],
  }) => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: name,
      phone: phone,
      phones: phones,
      createdAt: now,
      updatedAt: now,
    ),
  );

  group('Merge duplicate entities', () {
    test(
      'moves transactions/templates/phones and preserves settlements',
      () async {
        final source = await addEntity(
          'Rahul Sharma',
          phone: '9876501234',
          phones: const ['9876501234', '9123456780'],
        );
        final target = await addEntity(
          'Rahul S',
          phone: '9000000001',
          phones: const ['9000000001'],
        );
        final loan = await transactions.create(
          entityId: source,
          type: TransactionType.send,
          amountPaise: 500000,
          paymentMode: PaymentMode.upi,
          date: now,
          time: '10:00',
        );
        final repayment = await transactions.create(
          entityId: source,
          type: TransactionType.receive,
          amountPaise: 200000,
          paymentMode: PaymentMode.cash,
          date: now,
          time: '11:00',
        );
        await settlement.allocate(
          recoverableTransactionId: loan,
          receiveTransactionId: repayment,
          amountPaise: 200000,
        );
        await transactions.create(
          entityId: target,
          type: TransactionType.send,
          amountPaise: 100000,
          paymentMode: PaymentMode.cash,
          date: now,
          time: '12:00',
          isRecoverable: false,
        );
        final templates = TemplateRepository(
          AppDatabase.instance,
          transactions,
          activity,
        );
        final templateId = await templates.create(
          name: 'Source template',
          entityId: source,
          type: TransactionType.send,
          amountPaise: 10000,
          paymentModeKey: 'upi',
        );

        await entities.mergeEntities(sourceId: source, targetId: target);

        expect(await entities.getLedger(source), isNull);
        final merged = await entities.getLedger(target);
        expect(merged, isNotNull);
        expect(merged!.transactionCount, 3);
        expect(merged.entity.allPhones, [
          '9000000001',
          '9876501234',
          '9123456780',
        ]);
        // Settlement survived the move.
        expect(
          (await settlement.summaryForRecoverable(loan)).allocatedPaise,
          200000,
        );
        expect((await templates.getById(templateId))!.entityId, target);
        final actions = (await activity.recent())
            .map((e) => e['action'])
            .toList();
        expect(actions, contains('entity.merged'));
      },
    );

    test('rejects self-merge and missing entities', () async {
      final only = await addEntity('Solo');
      expect(
        () => entities.mergeEntities(sourceId: only, targetId: only),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => entities.mergeEntities(sourceId: only, targetId: 999999),
        throwsA(isA<ArgumentError>()),
      );
      expect(await entities.getLedger(only), isNotNull);
    });

    test('per-entity CSV export contains only that entity rows', () async {
      final a = await addEntity('A Person');
      final b = await addEntity('B Person');
      await transactions.create(
        entityId: a,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
        description: 'For A',
      );
      await transactions.create(
        entityId: b,
        type: TransactionType.send,
        amountPaise: 200000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
        description: 'For B',
      );
      final rows = await transactions.query(TransactionFilter(entityId: a));
      final csv = CsvService.transactionsToCsv(rows);
      expect(csv, contains('For A'));
      expect(csv, isNot(contains('For B')));
    });
  });
}
