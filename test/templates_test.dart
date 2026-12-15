import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/core/utils/app_date.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/transactions/data/settlement_repository.dart';
import 'package:namu/features/transactions/data/template_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_transaction.dart';
import 'package:namu/shared/models/transaction_template.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_template_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Transaction templates', () {
    test('v8 migrates to v9 additively and preserves existing data', () async {
      await AppDatabase.instance.close();
      final path = p.join(
        await databaseFactory.getDatabasesPath(),
        AppConstants.databaseName,
      );
      await databaseFactory.deleteDatabase(path);
      final raw = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 8,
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
            await db.execute('''
              CREATE TABLE categories (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL COLLATE NOCASE UNIQUE,
                color_value INTEGER,
                is_archived INTEGER NOT NULL DEFAULT 0,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE tags (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL COLLATE NOCASE UNIQUE,
                color_value INTEGER,
                created_at TEXT NOT NULL
              )
            ''');
            await db.insert('entities', {
              'type': 'person',
              'name': 'Old contact',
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
      final tables = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table'",
      )).map((row) => row['name'] as String).toSet();
      expect(tables.contains('transaction_templates'), isTrue);
      expect(tables.contains('template_tags'), isTrue);
      final indexes = (await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index'",
      )).map((row) => row['name'] as String).toSet();
      expect(indexes.contains('idx_transaction_templates_name'), isTrue);
      expect(indexes.contains('idx_template_tags_tag'), isTrue);
      expect((await db.query('entities')).single['name'], 'Old contact');
      expect(await db.query('transaction_templates'), isEmpty);
    });

    test('supports manual CRUD, search, rename and duplicate', () async {
      await AppDatabase.instance.deleteDatabaseFile();
      final db = await AppDatabase.instance.database;
      final templates = _templates();
      final entityId = await _insertEntity(db, 'Ravi');
      final categoryId = await _insertCategory(db, 'Bills');
      final tagId = await _insertTag(db, 'Monthly');

      final id = await templates.create(
        name: 'Rent',
        entityId: entityId,
        type: TransactionType.send,
        amountPaise: 1250000,
        paymentModeKey: 'upi',
        transactionTime: '18:30',
        description: 'Monthly rent',
        location: 'Home',
        isRecoverable: true,
        dueDate: DateTime(2026, 1, 5),
        expectedReturnDate: DateTime(2026, 1, 10),
        categoryId: categoryId,
        tagIds: [tagId],
      );

      expect((await templates.all(query: 'rent')).length, 1);
      expect((await templates.all(query: 'Ravi')).length, 1);
      expect((await templates.all(query: 'Bills')).length, 1);
      expect((await templates.all(query: 'Monthly')).length, 1);
      expect((await templates.all(query: 'upi')).length, 1);

      var saved = await templates.getById(id);
      expect(saved, isNotNull);
      expect(saved!.amountPaise, 1250000);
      expect(saved.transactionTime, '18:30');
      expect(saved.isRecoverable, isTrue);
      expect(saved.tagIds, [tagId]);
      expect(AppDate.isoDate(saved.dueDate!), '2026-01-05');

      await templates.update(
        id: id,
        name: 'Rent updated',
        entityId: entityId,
        type: TransactionType.send,
        amountPaise: 1300000,
        paymentModeKey: 'upi',
        isRecoverable: true,
        categoryId: categoryId,
        tagIds: [tagId],
      );
      await templates.rename(id, 'Rent renamed');
      saved = await templates.getById(id);
      expect(saved!.name, 'Rent renamed');
      expect(saved.amountPaise, 1300000);

      final copyId = await templates.duplicate(id);
      final copy = await templates.getById(copyId);
      expect(copy!.name, 'Rent renamed (copy)');
      expect(copy.amountPaise, saved.amountPaise);
      expect(copy.tagIds, saved.tagIds);
      expect(copy.id, isNot(id));

      await templates.delete(copyId);
      expect(await templates.getById(copyId), isNull);
      await templates.delete(id);
      expect(await templates.all(), isEmpty);
    });

    test(
      'create from transaction and quick repeat never reuse financial state',
      () async {
        await AppDatabase.instance.deleteDatabaseFile();
        final db = await AppDatabase.instance.database;
        final activity = ActivityLogRepository(AppDatabase.instance);
        final transactions = TransactionRepository(
          AppDatabase.instance,
          activity,
        );
        final templates = _templates();
        final entityId = await _insertEntity(db, 'Meera');
        final tagId = await _insertTag(db, 'Travel');

        final sendId = await transactions.create(
          entityId: entityId,
          type: TransactionType.send,
          amountPaise: 200000,
          paymentModeKey: 'upi',
          date: DateTime(2025, 3, 1),
          time: '11:45',
          description: 'Flight ticket',
          location: 'Airport',
          isRecoverable: true,
          dueDate: DateTime(2025, 3, 10),
          tagIds: [tagId],
          attachments: [
            TransactionAttachment(
              transactionId: 0,
              filePath: '${tempDir.path}/fake_receipt.jpg',
              fileType: 'image',
              fileName: 'fake_receipt.jpg',
              createdAt: DateTime(2025, 3, 1),
            ),
          ],
        );
        final receiveId = await transactions.create(
          entityId: entityId,
          type: TransactionType.receive,
          amountPaise: 50000,
          paymentModeKey: 'cash',
          date: DateTime(2025, 3, 5),
          time: '12:00',
        );
        final settlement = SettlementRepository(AppDatabase.instance, activity);
        await settlement.allocate(
          recoverableTransactionId: sendId,
          receiveTransactionId: receiveId,
          amountPaise: 50000,
        );

        final original = (await transactions.getById(sendId))!;
        final templateId = await templates.createFromTransaction(original);
        final template = (await templates.getById(templateId))!;
        expect(template.entityId, entityId);
        expect(template.amountPaise, 200000);
        expect(template.tagIds, [tagId]);
        expect(template.dueDate, DateTime(2025, 3, 10));

        final draft = TransactionDraft.fromTransaction(original);
        expect(draft.entityId, entityId);
        expect(draft.amountPaise, 200000);
        expect(draft.description, 'Flight ticket');
        expect(draft.date, AppDate.today());
        expect(draft.tagIds, [tagId]);

        final freshId = await templates.createTransactionFromTemplate(
          templateId,
        );
        expect(freshId, isNot(sendId));
        final fresh = (await transactions.getById(freshId))!;
        expect(fresh.attachments, isEmpty);
        expect(fresh.tags.map((tag) => tag.id), [tagId]);
        expect(
          (await settlement.summaryForRecoverable(freshId)).allocatedPaise,
          0,
        );
        expect(
          (await settlement.summaryForRecoverable(sendId)).allocatedPaise,
          50000,
        );
      },
    );

    test(
      'backup and restore includes templates and accepts older backups',
      () async {
        await AppDatabase.instance.deleteDatabaseFile();
        final db = await AppDatabase.instance.database;
        final templates = _templates();
        final entityId = await _insertEntity(db, 'Kavya');
        final tagId = await _insertTag(db, 'Fuel');
        await templates.create(
          name: 'Petrol',
          entityId: entityId,
          type: TransactionType.send,
          amountPaise: 300000,
          paymentModeKey: 'card',
          isRecoverable: false,
          tagIds: [tagId],
        );
        await templates.create(
          name: 'Groceries',
          entityId: entityId,
          type: TransactionType.receive,
          amountPaise: 150000,
          paymentModeKey: 'upi',
        );

        final service = BackupService(AppDatabase.instance);
        final bytes = await service.createBackupBytes();
        final inspected = await service.inspect(bytes);
        final counts = inspected['counts'] as Map;
        expect(counts['templates'], 2);

        await AppDatabase.instance.deleteDatabaseFile();
        final restored = await service.restore(
          bytes: bytes,
          makeSafetyBackup: false,
        );
        expect(restored.templates, 2);
        expect((await _templates().all()).length, 2);
        expect((await _templates().all(query: 'Fuel')).single.tagIds, [tagId]);

        final legacy = _withoutTemplateTables(bytes);
        await AppDatabase.instance.deleteDatabaseFile();
        final legacyResult = await service.restore(
          bytes: legacy,
          makeSafetyBackup: false,
        );
        expect(legacyResult.templates, 0);
        expect(legacyResult.entities, 1);
        expect(await _templates().all(), isEmpty);
      },
    );

    test('restore skips orphan template rows and invalid tag links', () async {
      await AppDatabase.instance.deleteDatabaseFile();
      final db = await AppDatabase.instance.database;
      final templates = _templates();
      final entityId = await _insertEntity(db, 'Arjun');
      final tagId = await _insertTag(db, 'School');
      final templateId = await templates.create(
        name: 'Fees',
        entityId: entityId,
        type: TransactionType.send,
        amountPaise: 500000,
        paymentModeKey: 'bankTransfer',
        isRecoverable: false,
        tagIds: [tagId],
      );

      final service = BackupService(AppDatabase.instance);
      final bytes = await service.createBackupBytes();
      final cleaned = _withInvalidTemplateRelationships(
        bytes,
        templateId,
        tagId,
      );
      await AppDatabase.instance.deleteDatabaseFile();
      await service.restore(bytes: cleaned, makeSafetyBackup: false);

      final rows = await _templates().all();
      expect(rows.length, 1);
      expect(rows.single.categoryId, isNull);
      expect(rows.single.tagIds, isEmpty);
    });
  });
}

TemplateRepository _templates() => TemplateRepository(
  AppDatabase.instance,
  TransactionRepository(
    AppDatabase.instance,
    ActivityLogRepository(AppDatabase.instance),
  ),
  ActivityLogRepository(AppDatabase.instance),
);

Future<int> _insertEntity(Database db, String name) {
  return db.insert('entities', {
    'type': 'person',
    'name': name,
    'opening_balance_paise': 0,
    'opening_balance_type': 'none',
    'is_archived': 0,
    'created_at': '2025-01-01T00:00:00.000Z',
    'updated_at': '2025-01-01T00:00:00.000Z',
  });
}

Future<int> _insertCategory(Database db, String name) {
  return db.insert('categories', {
    'name': name,
    'color_value': 4281234567,
    'is_archived': 0,
    'created_at': '2025-01-01T00:00:00.000Z',
    'updated_at': '2025-01-01T00:00:00.000Z',
  });
}

Future<int> _insertTag(Database db, String name) {
  return db.insert('tags', {
    'name': name,
    'color_value': 4281234567,
    'created_at': '2025-01-01T00:00:00.000Z',
  });
}

Uint8List _withoutTemplateTables(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final database = _readArchiveMap(archive, 'database.json');
  (database['tables'] as Map).remove('transaction_templates');
  (database['tables'] as Map).remove('template_tags');
  database['databaseVersion'] = 8;
  _writeArchiveMap(archive, 'database.json', database);

  final manifest = _readArchiveMap(archive, 'manifest.json');
  manifest['databaseVersion'] = 8;
  (manifest['counts'] as Map).remove('templates');
  _writeArchiveMap(archive, 'manifest.json', manifest);
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

Uint8List _withInvalidTemplateRelationships(
  Uint8List bytes,
  int templateId,
  int tagId,
) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final database = _readArchiveMap(archive, 'database.json');
  final tables = database['tables'] as Map;
  final templateRows = tables['transaction_templates'] as List;
  final first = Map<String, Object?>.from(templateRows.first as Map);
  first['category_id'] = 987654;
  final orphan = Map<String, Object?>.from(first)
    ..['id'] = 987654
    ..['name'] = 'Orphan'
    ..['entity_id'] = 987654;
  tables['transaction_templates'] = [first, orphan];
  tables['template_tags'] = [
    {'template_id': templateId, 'tag_id': 987654},
    {'template_id': 987654, 'tag_id': tagId},
  ];
  _writeArchiveMap(archive, 'database.json', database);
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

Map<String, Object?> _readArchiveMap(Archive archive, String name) {
  final file = archive.files.firstWhere((item) => item.name == name);
  final decoded = jsonDecode(utf8.decode(file.content as List<int>));
  return (decoded as Map).map((key, value) => MapEntry(key.toString(), value));
}

void _writeArchiveMap(
  Archive archive,
  String name,
  Map<String, Object?> value,
) {
  final existing = archive.files
      .where((item) => item.name == name)
      .toList(growable: false);
  if (existing.isEmpty) return;
  final bytes = utf8.encode(jsonEncode(value));
  final replacement = ArchiveFile(name, bytes.length, bytes);
  replacement.compress = existing.first.compress;
  archive.addFile(replacement);
}
