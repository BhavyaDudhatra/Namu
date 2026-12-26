import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/dashboard/data/quick_spend_repository.dart';
import 'package:namu/features/dashboard/data/quick_spends.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late AppDatabase database;
  late QuickSpendRepository repository;
  late EntityRepository entities;
  late TransactionRepository transactions;
  final now = DateTime(2026, 5, 4, 12, 0);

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
    final activity = ActivityLogRepository(database);
    entities = EntityRepository(database, activity);
    transactions = TransactionRepository(database, activity);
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

  test('renaming a quick spend renames its General transactions', () async {
    final general = await entities.getOrCreateGeneralEntity();
    final raviId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Ravi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    Future<int> txFor(int entityId, String description) => transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 10000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:15',
      description: description,
      isRecoverable: false,
    );
    final generalLunch = await txFor(general.id!, 'Lunch');
    final raviLunch = await txFor(raviId, 'Lunch');
    final generalOther = await txFor(general.id!, 'Other');

    final spendId = await repository.create(
      label: 'Lunch',
      description: 'Lunch',
      iconName: 'restaurant',
      amountPaise: 0,
    );
    // Label-only rename (editor keeps the old note text): the note follows
    // the new name, and already-recorded General entries are renamed too.
    await repository.update(
      id: spendId,
      label: 'Brunch',
      description: 'Lunch',
      iconName: 'restaurant',
      amountPaise: 0,
    );
    final spend = await repository.getById(spendId);
    expect(spend?.label, 'Brunch');
    expect(spend?.description, 'Brunch');
    expect((await transactions.getById(generalLunch))!.description, 'Brunch');
    // Same-word entries for real people, and unrelated notes, stay put.
    expect((await transactions.getById(raviLunch))!.description, 'Lunch');
    expect((await transactions.getById(generalOther))!.description, 'Other');
  });

  test('amount is optional on create and edit (zero stores fine)', () async {
    final id = await repository.create(
      label: 'Tea',
      description: 'Tea / coffee',
      iconName: 'cafe',
      amountPaise: 0,
    );
    expect((await repository.getById(id))!.amountPaise, 0);
    await repository.update(
      id: id,
      label: 'Tea',
      description: 'Tea / coffee',
      iconName: 'cafe',
      amountPaise: 2500,
    );
    expect((await repository.getById(id))!.amountPaise, 2500);
    await repository.update(
      id: id,
      label: 'Tea',
      description: 'Tea / coffee',
      iconName: 'cafe',
      amountPaise: 0,
    );
    expect((await repository.getById(id))!.amountPaise, 0);
  });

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
    expect(AppConstants.databaseVersion, 19);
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

  test('v18 repair assigns deterministic preset identities', () async {
    // Force seeding first (all() runs the idempotent seed step).
    await repository.all();
    var db = await database.database;
    // Legacy shape: seeded row with NULL sync_id, as on phones that seeded
    // before deterministic preset IDs existed.
    await db.update('quick_spends', {
      'sync_id': null,
    }, where: "label = 'Medicine'");
    await db.execute('PRAGMA user_version = 18');
    await database.close();

    final upgraded = await database.database;
    final rows = await upgraded.query(
      'quick_spends',
      where: "label = 'Medicine'",
    );
    expect(rows, hasLength(1));
    expect(rows.single['sync_id'], 'preset-medicine');
  });
}
