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
    tempDir = await Directory.systemTemp.createTemp('namu_sync_id_test_');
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

  Future<int> makeEntity(String name) => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: name,
      createdAt: now,
      updatedAt: now,
    ),
  );

  group('sync identity (v14)', () {
    test('created entities and transactions receive unique sync IDs', () async {
      final eid = await makeEntity('Rahul');
      final ledger = await entities.getLedger(eid);
      final entitySyncId = ledger!.entity.syncId;
      expect(entitySyncId, isNotNull);
      expect(entitySyncId, matches(RegExp(r'^[0-9a-f-]{36}$')));

      final txId = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 12000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
        description: 'Lunch',
      );
      final tx = await transactions.getById(txId);
      expect(tx!.syncId, isNotNull);
      expect(tx.syncId, isNot(ledger.entity.syncId));
    });

    test('entity update preserves the stored sync ID', () async {
      final eid = await makeEntity('Rahul');
      final before = (await entities.getLedger(eid))!.entity;
      // Simulate a caller that does not carry the sync ID.
      final edited = LedgerEntity(
        id: eid,
        type: before.type,
        name: 'Rahul Sharma',
        phone: '+919876543210',
        createdAt: before.createdAt,
        updatedAt: DateTime.now(),
      );
      await entities.update(edited);
      final after = (await entities.getLedger(eid))!.entity;
      expect(after.syncId, before.syncId);
      expect(after.name, 'Rahul Sharma');
    });

    test('purging a trashed transaction records a tombstone', () async {
      final eid = await makeEntity('Rahul');
      final txId = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 5000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '09:00',
        description: 'Tea',
        isRecoverable: false,
      );
      final syncId = (await transactions.getById(txId))!.syncId;
      await transactions.delete(txId);
      await transactions.purge(txId);

      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        'sync_tombstones',
        where: 'sync_id = ?',
        whereArgs: [syncId],
      );
      expect(rows, hasLength(1));
      expect(rows.first['kind'], 'transaction');
      expect(await transactions.getById(txId), isNull);
    });

    test('sync_id is unique across transactions', () async {
      final eid = await makeEntity('Rahul');
      final txId = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 5000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '09:00',
        description: 'Tea',
      );
      final syncId = (await transactions.getById(txId))!.syncId;
      final db = await AppDatabase.instance.database;
      await expectLater(
        db.insert('transactions', {
          'entity_id': eid,
          'transaction_type': 'send',
          'amount_paise': 100,
          'payment_mode': 'cash',
          'transaction_date': '2025-03-10',
          'transaction_time': '09:00',
          'sync_id': syncId,
          'created_at': now.toUtc().toIso8601String(),
          'updated_at': now.toUtc().toIso8601String(),
        }),
        throwsA(isA<DatabaseException>()),
      );
    });
  });
}
