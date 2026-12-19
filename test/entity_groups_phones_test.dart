import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_groups_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Entity groups', () {
    test('preset groups are seeded', () async {
      final groups = await entities.groups();
      final names = groups.map((g) => g.name).toList();
      expect(
        names,
        containsAll(['Family', 'Friends', 'Customers', 'Suppliers']),
      );
    });

    test('assign group, filter by it, and create custom group', () async {
      final family = await entities.groupByName('Family');
      expect(family, isNotNull);
      final customId = await entities.createGroup('Office');
      expect(await entities.createGroup('office'), customId);

      final inFamily = await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Cousin',
          groupId: family!.id,
          createdAt: now,
          updatedAt: now,
        ),
      );
      await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Colleague',
          groupId: customId,
          createdAt: now,
          updatedAt: now,
        ),
      );

      final ledger = await entities.getLedger(inFamily);
      expect(ledger!.entity.groupId, family.id);
      expect(ledger.entity.groupName, 'Family');

      final filtered = await entities.getLedgers(groupId: family.id);
      expect(filtered.map((l) => l.entity.id), [inFamily]);
    });
  });

  group('Multiple phones', () {
    test(
      'stores several numbers, searches by any, updates replace them',
      () async {
        final id = await entities.create(
          LedgerEntity(
            type: EntityType.person,
            name: 'Rahul',
            phone: '9876501234',
            phones: const ['9876501234', '9123456780'],
            createdAt: now,
            updatedAt: now,
          ),
        );
        var ledger = await entities.getLedger(id);
        expect(ledger!.entity.allPhones, ['9876501234', '9123456780']);
        expect(await entities.phonesForEntity(id), [
          '9876501234',
          '9123456780',
        ]);

        final bySecond = await entities.getLedgers(search: '9123456780');
        expect(bySecond.map((l) => l.entity.id), [id]);

        ledger = await entities.getLedger(id);
        await entities.update(
          ledger!.entity.copyWith(
            phone: '9000000001',
            phones: const ['9000000001', '9000000002', '9000000002'],
          ),
        );
        ledger = await entities.getLedger(id);
        expect(ledger!.entity.allPhones, ['9000000001', '9000000002']);
        expect(await entities.getLedgers(search: '9123456780'), isEmpty);
      },
    );

    test('legacy single phone still works without phones list', () async {
      final id = await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Legacy',
          phone: '8000000000',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final ledger = await entities.getLedger(id);
      expect(ledger!.entity.allPhones, ['8000000000']);
    });
  });

  group('Migration', () {
    test('v12 migrates to v13: groups seeded, phones mirrored', () async {
      await AppDatabase.instance.close();
      final path = p.join(
        await databaseFactory.getDatabasesPath(),
        AppConstants.databaseName,
      );
      await databaseFactory.deleteDatabase(path);
      final raw = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 12,
          onConfigure: (db) async {
            await db.execute('PRAGMA foreign_keys = ON');
          },
          onCreate: (db, _) async {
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
                credit_limit_paise INTEGER,
                is_archived INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.insert('entities', {
              'type': 'person',
              'name': 'Old Contact',
              'phone': '9876501234',
              'opening_balance_paise': 0,
              'opening_balance_type': 'none',
              'is_archived': 0,
              'created_at': '2025-01-01T00:00:00.000Z',
              'updated_at': '2025-01-01T00:00:00.000Z',
            });
          },
        ),
      );
      await raw.close();

      final db = await AppDatabase.instance.database;
      final columns = await db.rawQuery('PRAGMA table_info(entities)');
      expect(columns.map((r) => r['name']), contains('group_id'));
      final groups = await db.query('entity_groups');
      expect(
        groups.map((g) => g['name']),
        containsAll(['Family', 'Friends', 'Customers', 'Suppliers']),
      );
      final phones = await db.query('entity_phones');
      expect(phones.single['phone'], '9876501234');
      final entity = (await db.query('entities')).single;
      expect(entity['phone'], '9876501234');
      expect(entity['group_id'], isNull);
    });
  });
}
