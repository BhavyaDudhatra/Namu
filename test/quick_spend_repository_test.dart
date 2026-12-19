import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/dashboard/data/quick_spend_repository.dart';
import 'package:namu/features/dashboard/data/quick_spends.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late QuickSpendRepository repository;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_quick_spend_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    database = AppDatabase.instance;
    repository = QuickSpendRepository(database);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  test(
    'seeds presets once and stores amounts for filtering and sorting',
    () async {
      final initial = await repository.all();
      expect(initial, hasLength(quickSpendPresets.length));

      final lunch = initial.firstWhere((item) => item.label == 'Lunch');
      await repository.rememberAmount(lunch.id, 24000);
      final taxiId = await repository.create(
        label: 'Taxi',
        description: 'Cab ride to office',
        iconName: 'bus',
        amountPaise: 75000,
      );
      expect(taxiId, greaterThan(0));

      final byQuery = await repository.all(query: 'cab ride');
      expect(byQuery, hasLength(1));
      expect(byQuery.single.label, 'Taxi');

      final highToLow = await repository.all(sort: QuickSpendSort.amountDesc);
      expect(highToLow.first.label, 'Taxi');
      expect(highToLow.first.amountPaise, 75000);

      final lowToHigh = await repository.all(sort: QuickSpendSort.amountAsc);
      expect(lowToHigh.last.label, 'Taxi');
      expect(lowToHigh.first.amountPaise, 0);

      final byName = await repository.all(sort: QuickSpendSort.label);
      expect(byName.first.label, 'Bills');

      final remembered = await repository.getById(lunch.id);
      expect(remembered?.amountPaise, 24000);
    },
  );

  test(
    'edits, soft-deletes and rejects duplicate names without resurrecting',
    () async {
      final id = await repository.create(
        label: 'Snacks',
        description: 'Evening snacks',
        iconName: 'cafe',
        amountPaise: 5000,
      );
      await repository.update(
        id: id,
        label: 'Evening snacks',
        description: 'Snack break',
        iconName: 'restaurant',
        amountPaise: 7550,
      );
      final edited = await repository.getById(id);
      expect(edited?.label, 'Evening snacks');
      expect(edited?.amountPaise, 7550);

      await expectLater(
        repository.create(
          label: 'EVENING SNACKS',
          description: 'Duplicate',
          iconName: 'bag',
          amountPaise: 100,
        ),
        throwsArgumentError,
      );

      await repository.delete(id);
      await repository.ensureSeeded();
      final remaining = await repository.all();
      expect(
        remaining.map((item) => item.label),
        isNot(contains('Evening snacks')),
      );
      final deleted = await repository.getById(id);
      expect(deleted?.isDeleted, isTrue);
    },
  );

  test('backup and restore preserve custom quick spends and amounts', () async {
    final initial = await repository.all();
    final lunch = initial.firstWhere((item) => item.label == 'Lunch');
    await repository.rememberAmount(lunch.id, 18500);
    await repository.create(
      label: 'Parking',
      description: 'Parking fee',
      iconName: 'payments',
      amountPaise: 3000,
    );

    final bytes = await BackupService(database).createBackupBytes();
    await database.clearAllData();
    final afterClear = await repository.all();
    expect(afterClear.map((item) => item.label), isNot(contains('Parking')));

    await BackupService(database)
        .restore(bytes: bytes, makeSafetyBackup: false);
    final restored = await repository.all();
    expect(restored.map((item) => item.label), contains('Parking'));
    expect(
      restored.firstWhere((item) => item.label == 'Lunch').amountPaise,
      18500,
    );
  });

  test('v14 upgrade adds the table additively', () async {
    final db = await database.database;
    await db.insert('settings', {
      'setting_key': 'migration_marker',
      'setting_value': 'kept',
    });
    await db.execute('DROP TABLE IF EXISTS quick_spends');
    await db.execute('PRAGMA user_version = 14');
    await database.close();

    final upgraded = await database.database;
    final tables = await upgraded.query(
      'sqlite_master',
      where: "type = 'table' AND name = 'quick_spends'",
    );
    expect(tables, hasLength(1));
    final marker = await upgraded.query(
      'settings',
      where: 'setting_key = ?',
      whereArgs: ['migration_marker'],
    );
    expect(marker.single['setting_value'], 'kept');
    expect((await repository.all()).length, quickSpendPresets.length);
    expect(AppConstants.databaseVersion, 17);
    final columns = await upgraded.rawQuery('PRAGMA table_info(transactions)');
    expect(
      columns.map((c) => c['name']),
      contains('created_by'),
      reason: 'v15 -> v16 adds the transaction creator column additively',
    );
    final entityColumns = await upgraded.rawQuery(
      'PRAGMA table_info(entities)',
    );
    expect(
      entityColumns.map((c) => c['name']),
      contains('created_by'),
      reason: 'v16 -> v17 adds the entity creator column additively',
    );
  });
}
