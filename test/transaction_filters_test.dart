import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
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
  final now = DateTime(2026, 5, 4, 12, 0);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_tx_filter_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<void> setMemberName(String? name) async {
    final db = await AppDatabase.instance.database;
    if (name == null) {
      await db.delete(
        'settings',
        where: 'setting_key = ?',
        whereArgs: [AppConstants.settingVirtualMemberName],
      );
    } else {
      await db.insert('settings', {
        'setting_key': AppConstants.settingVirtualMemberName,
        'setting_value': name,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<int> person(String name) => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: name,
      createdAt: now,
      updatedAt: now,
    ),
  );

  Future<void> send(
    int entityId, {
    required String description,
    int amountPaise = 10000,
  }) => transactions.create(
    entityId: entityId,
    type: TransactionType.send,
    amountPaise: amountPaise,
    paymentMode: PaymentMode.cash,
    date: now,
    time: '10:00',
    description: description,
    isRecoverable: false,
  );

  test(
    'entity, quick-spend item and creator filters combine with AND',
    () async {
      final general = await person('General');
      final ravi = await person('Ravi Sharma');

      await setMemberName('Asha');
      await send(general, description: 'Tea / coffee');
      await send(general, description: 'Lunch');
      await send(general, description: 'Tea snacks');

      await setMemberName('Ravi');
      await send(ravi, description: 'Tea / coffee', amountPaise: 20000);
      await send(general, description: 'Lunch', amountPaise: 30000);

      // Specific entity.
      final byEntity = await transactions.query(
        TransactionFilter(entityId: ravi),
      );
      expect(byEntity, hasLength(1));
      expect(byEntity.single.entityName, 'Ravi Sharma');

      // Quick-spend item: exact note, case-insensitive — "Tea snacks" is not
      // a match for the Tea / coffee item.
      final byItem = await transactions.query(
        const TransactionFilter(description: 'tea / coffee'),
      );
      expect(byItem, hasLength(2));
      expect(
        byItem.map((t) => t.entityName),
        containsAll(['General', 'Ravi Sharma']),
      );

      // Virtual-book creator name, case-insensitive.
      final byCreator = await transactions.query(
        const TransactionFilter(createdBy: 'asha'),
      );
      expect(byCreator, hasLength(3));
      expect(byCreator.every((t) => t.createdBy == 'Asha'), isTrue);

      // All three together narrow to one entry.
      final combined = await transactions.query(
        TransactionFilter(
          entityId: general,
          description: 'Lunch',
          createdBy: 'Ravi',
        ),
      );
      expect(combined, hasLength(1));
      expect(combined.single.amountPaise, 30000);

      // Creator list for the filter dropdown, and text search by creator.
      expect(await transactions.distinctCreators(), ['Asha', 'Ravi']);
      final searched = await transactions.query(
        const TransactionFilter(query: 'Asha'),
      );
      expect(searched, hasLength(3));

      // Active-filter counting includes the new fields.
      expect(
        const TransactionFilter(
          entityId: 1,
          description: 'Lunch',
          createdBy: 'Asha',
        ).activeCount,
        3,
      );
      expect(
        const TransactionFilter(description: 'Lunch')
            .copyWith(description: null)
            .description,
        isNull,
      );
    },
  );

  test(
    'personal book without a member name has no creators to filter',
    () async {
      final general = await person('General');
      await send(general, description: 'Lunch');
      expect(await transactions.distinctCreators(), isEmpty);
      expect(
        await transactions.query(const TransactionFilter(createdBy: 'Asha')),
        isEmpty,
      );
    },
  );
}
