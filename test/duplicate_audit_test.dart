import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_dupaudit_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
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
    int amount = 100000,
    DateTime? date,
    String? description,
    TransactionType type = TransactionType.send,
  }) => transactions.create(
    entityId: entityId,
    type: type,
    amountPaise: amount,
    paymentMode: PaymentMode.upi,
    date: date ?? now,
    time: '10:00',
    description: description,
  );

  group('Duplicate detection', () {
    test('matches same entity/type/amount/date and description', () async {
      final eid = await addEntity('Rahul');
      final id = await addTx(entityId: eid, description: 'Rent March');

      final hits = await transactions.findLikelyDuplicates(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        date: now,
        description: 'rent march',
      );
      expect(hits.map((t) => t.id), [id]);

      // Different amount or date does not match.
      expect(
        await transactions.findLikelyDuplicates(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 99999,
          date: now,
        ),
        isEmpty,
      );
      expect(
        await transactions.findLikelyDuplicates(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 100000,
          date: now.add(const Duration(days: 1)),
        ),
        isEmpty,
      );
      // Editing excludes itself.
      expect(
        await transactions.findLikelyDuplicates(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 100000,
          date: now,
          excludeId: id,
        ),
        isEmpty,
      );
      // Trashed entries no longer warn.
      await transactions.delete(id);
      expect(
        await transactions.findLikelyDuplicates(
          entityId: eid,
          type: TransactionType.send,
          amountPaise: 100000,
          date: now,
        ),
        isEmpty,
      );
    });
  });

  group('Audit log', () {
    test('records create, trash and restore newest-first', () async {
      final eid = await addEntity('Rahul');
      final id = await addTx(entityId: eid, description: 'Advance');
      await transactions.delete(id);
      await transactions.restore(id);

      final recent = await activity.recent();
      final actions = recent.map((e) => e['action']).toList();
      expect(actions, contains('transaction.created'));
      expect(actions, contains('transaction.deleted'));
      expect(actions, contains('transaction.restored'));
      // Newest (restore) comes before older entries.
      expect(
        actions.indexOf('transaction.restored'),
        lessThan(actions.indexOf('transaction.created')),
      );
      final created = recent.firstWhere(
        (e) => e['action'] == 'transaction.created',
      );
      expect(created['transaction_id'], id);
      expect(created['entity_id'], eid);
    });
  });
}
