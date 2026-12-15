import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/organization_repository.dart';
import 'package:namu/features/transactions/data/payment_mode_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:namu/shared/models/organization.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late OrganizationRepository organization;
  late PaymentModeRepository paymentModes;

  final now = DateTime(2025, 4, 10, 12, 0);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_org_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    organization = OrganizationRepository(AppDatabase.instance, activity);
    paymentModes = PaymentModeRepository(AppDatabase.instance, activity);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<int> entity([String name = 'Rahul']) => entities.create(
    LedgerEntity(
      type: EntityType.person,
      name: name,
      createdAt: now,
      updatedAt: now,
    ),
  );

  Future<int> send(
    int entityId, {
    required int amount,
    int? categoryId,
    List<int> tagIds = const [],
    String description = '',
  }) => transactions.create(
    entityId: entityId,
    type: TransactionType.send,
    amountPaise: amount,
    paymentMode: PaymentMode.cash,
    date: now,
    time: '10:00',
    description: description,
    categoryId: categoryId,
    tagIds: tagIds,
  );

  group('Categories and tags', () {
    test('categories can be created, renamed and archived', () async {
      final id = await organization.createCategory('Rent');
      expect(id, greaterThan(0));
      expect((await organization.categories()).single.displayName, 'Rent');

      final loaded = await organization.category(id);
      await organization.updateCategory(
        TransactionCategory(
          id: loaded!.id,
          name: 'House Rent',
          colorValue: loaded.colorValue,
          createdAt: loaded.createdAt,
          updatedAt: now,
        ),
      );
      expect((await organization.category(id))!.displayName, 'House Rent');

      expect(
        () => organization.createCategory('house rent'),
        throwsA(isA<ArgumentError>()),
      );

      await organization.updateCategory(
        TransactionCategory(
          id: id,
          name: 'House Rent',
          colorValue: loaded.colorValue,
          isArchived: true,
          createdAt: loaded.createdAt,
          updatedAt: now,
        ),
      );
      expect(await organization.categories(includeArchived: false), isEmpty);
      expect(await organization.categories(), hasLength(1));
    });

    test('tags are unique ignoring case and can be renamed', () async {
      final id = await organization.createTag('Urgent');
      expect(
        () => organization.createTag('URGENT'),
        throwsA(isA<ArgumentError>()),
      );
      final loaded = await organization.tag(id);
      await organization.updateTag(
        TransactionTag(
          id: loaded!.id,
          name: 'Priority',
          colorValue: loaded.colorValue,
          createdAt: loaded.createdAt,
        ),
      );
      expect((await organization.tag(id))!.displayName, 'Priority');
      expect((await organization.tagByName('priority'))!.id, id);
    });

    test(
      'transactions store category and tags and can be filtered by them',
      () async {
        final eid = await entity();
        final rent = await organization.createCategory('Rent');
        final medical = await organization.createCategory('Medical');
        final urgent = await organization.createTag('Urgent');
        final reimbursable = await organization.createTag('Reimbursable');

        await send(
          eid,
          amount: 20000,
          categoryId: rent,
          tagIds: [urgent],
          description: 'Landlord',
        );
        await send(
          eid,
          amount: 5000,
          categoryId: medical,
          tagIds: [urgent, reimbursable],
          description: 'Pharmacy',
        );

        final byCategory = await transactions.query(
          TransactionFilter(categoryId: rent),
        );
        expect(byCategory, hasLength(1));
        expect(byCategory.single.categoryLabel, 'Rent');
        expect(byCategory.single.tagsLabel, 'Urgent');

        final byTag = await transactions.query(
          TransactionFilter(tagId: reimbursable),
        );
        expect(byTag, hasLength(1));
        expect(byTag.single.amountPaise, 5000);

        final byCategorySearch = await transactions.query(
          const TransactionFilter(query: 'medical'),
        );
        expect(byCategorySearch, hasLength(1));
        final byTagSearch = await transactions.query(
          const TransactionFilter(query: 'reimbursable'),
        );
        expect(byTagSearch.single.description, 'Pharmacy');

        final filter = const TransactionFilter(categoryId: 1, tagId: 2);
        expect(filter.activeCount, 2);
        expect(filter.hasAnyFilter, isTrue);
        expect(filter.copyWith(categoryId: null).categoryId, isNull);
      },
    );

    test('editing a transaction replaces its organization links', () async {
      final eid = await entity();
      final rent = await organization.createCategory('Rent');
      final travel = await organization.createCategory('Travel');
      final first = await organization.createTag('First');
      final second = await organization.createTag('Second');
      final id = await send(
        eid,
        amount: 10000,
        categoryId: rent,
        tagIds: [first],
      );

      await transactions.update(
        id: id,
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 12000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
        categoryId: travel,
        tagIds: [second],
      );

      final updated = await transactions.getById(id);
      expect(updated!.categoryLabel, 'Travel');
      expect(updated.tags, hasLength(1));
      expect(updated.tags.single.displayName, 'Second');
    });

    test('deleting labels preserves every transaction', () async {
      final eid = await entity();
      final category = await organization.createCategory('Rent');
      final tag = await organization.createTag('Urgent');
      final id = await send(
        eid,
        amount: 20000,
        categoryId: category,
        tagIds: [tag],
      );

      await organization.deleteCategory(category);
      var tx = await transactions.getById(id);
      expect(tx!.categoryId, isNull);
      expect(tx.amountPaise, 20000);

      await organization.deleteTag(tag);
      tx = await transactions.getById(id);
      expect(tx!.tags, isEmpty);
      expect(await transactions.count(), 1);
      expect((await entities.getLedger(eid))!.outstandingPaise, 20000);
    });

    test('custom payment modes are stored, filterable and preserved', () async {
      final eid = await entity();
      final key = await paymentModes.resolveOrCreate('Wallet');
      expect(key, 'Wallet');
      final id = await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 1500,
        paymentModeKey: key,
        date: now,
        time: '10:00',
      );
      final tx = await transactions.getById(id);
      expect(tx!.paymentModeLabel, 'Wallet');
      expect(tx.paymentModeStorageKey, 'Wallet');

      final filtered = await transactions.query(
        const TransactionFilter(paymentModeKey: 'Wallet'),
      );
      expect(filtered, hasLength(1));

      final service = BackupService(AppDatabase.instance);
      final bytes = await service.createBackupBytes();
      final manifest = await service.inspect(bytes);
      expect((manifest['counts'] as Map)['paymentModes'], 1);
      await AppDatabase.instance.clearAllData();
      final result = await service.restore(
        bytes: bytes,
        makeSafetyBackup: false,
      );
      expect(result.paymentModes, 1);
      final restored = await transactions.getById(id);
      expect(restored!.paymentModeLabel, 'Wallet');

      await paymentModes.delete((await paymentModes.all()).single.id!);
      final afterDelete = await transactions.getById(id);
      expect(afterDelete!.paymentModeLabel, 'Wallet');
      expect(afterDelete.amountPaise, 1500);
    });

    test('backup and restore preserve categories, tags and links', () async {
      final eid = await entity();
      final category = await organization.createCategory('Rent');
      final tag = await organization.createTag('Urgent');
      await send(eid, amount: 30000, categoryId: category, tagIds: [tag]);

      final service = BackupService(AppDatabase.instance);
      final bytes = await service.createBackupBytes();
      final manifest = await service.inspect(bytes);
      final counts = manifest['counts'] as Map;
      expect(counts['categories'], 1);
      expect(counts['tags'], 1);
      expect(counts['transactionTags'], 1);
      expect(counts['paymentModes'], 0);

      await AppDatabase.instance.clearAllData();
      expect(await organization.categories(), isEmpty);
      final result = await service.restore(
        bytes: bytes,
        makeSafetyBackup: false,
      );
      expect(result.categories, 1);
      expect(result.tags, 1);
      expect(result.paymentModes, 0);

      final restored = await transactions.query(const TransactionFilter());
      expect(restored, hasLength(1));
      expect(restored.single.categoryLabel, 'Rent');
      expect(restored.single.tagsLabel, 'Urgent');
    });
  });

  group('Migration safety', () {
    test('v5 upgrades to v6 additively and keeps existing rows', () async {
      await AppDatabase.instance.close();
      final path = p.join(tempDir.path, AppConstants.databaseName);
      await deleteDatabase(path);
      final oldDb = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 5,
          onCreate: (db, version) async {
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
            await db.execute('''
              CREATE TABLE transactions (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                entity_id INTEGER NOT NULL,
                transaction_type TEXT NOT NULL,
                amount_paise INTEGER NOT NULL,
                payment_mode TEXT NOT NULL,
                transaction_date TEXT NOT NULL,
                transaction_time TEXT NOT NULL,
                description TEXT,
                location TEXT,
                is_recoverable INTEGER NOT NULL DEFAULT 1,
                due_date TEXT,
                expected_return_date TEXT,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE activity_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                action TEXT NOT NULL,
                entity_id INTEGER,
                transaction_id INTEGER,
                description TEXT,
                timestamp TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE receivable_allocations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                recoverable_transaction_id INTEGER NOT NULL,
                receive_transaction_id INTEGER NOT NULL,
                allocated_amount_paise INTEGER NOT NULL CHECK (allocated_amount_paise > 0),
                created_at TEXT NOT NULL
              )
            ''');
          },
        ),
      );
      await oldDb.insert('entities', {
        'type': 'person',
        'name': 'Migrated Entity',
        'opening_balance_paise': 10000,
        'opening_balance_type': 'get',
        'is_archived': 0,
        'created_at': now.toUtc().toIso8601String(),
        'updated_at': now.toUtc().toIso8601String(),
      });
      await oldDb.insert('transactions', {
        'entity_id': 1,
        'transaction_type': 'send',
        'amount_paise': 5000,
        'payment_mode': 'cash',
        'transaction_date': '2025-04-10',
        'transaction_time': '10:00',
        'is_recoverable': 1,
        'created_at': now.toUtc().toIso8601String(),
        'updated_at': now.toUtc().toIso8601String(),
      });
      await oldDb.close();

      final db = await AppDatabase.instance.database;
      final row = (await db.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [1],
      )).single;
      expect(row['amount_paise'], 5000);
      expect(row['category_id'], isNull);
      expect(await db.query('categories'), isEmpty);
      expect(await db.query('tags'), isEmpty);

      final indexes = await db.query(
        'sqlite_master',
        where: "type = 'index' AND name IN ('idx_transactions_category','idx_transaction_tags_tag')",
      );
      expect(indexes, hasLength(2));
      final tables = await db.query(
        'sqlite_master',
        where: "type = 'table' AND name = 'payment_modes'",
      );
      expect(tables, hasLength(1));

      final categoryId = await organization.createCategory('Migrated Category');
      await db.update(
        'transactions',
        {'category_id': categoryId},
        where: 'id = ?',
        whereArgs: [1],
      );
      final linked = await transactions.query(const TransactionFilter());
      expect(linked.single.categoryLabel, 'Migrated Category');
      expect((await entities.getLedger(1))!.outstandingPaise, 15000);
    });
  });
}
