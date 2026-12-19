import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/books/data/books_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/shared/models/book.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late BooksRepository books;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_books_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    books = BooksRepository();
    await books.clearRegistryForTesting();
    await AppDatabase.instance.switchToBookFile(AppConstants.databaseName);
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await books.close();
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

  Future<List<String>> visibleNames() async {
    final ledgers = await entities.getLedgers();
    return ledgers.map((l) => l.entity.displayName).toList();
  }

  group('Multiple books', () {
    test('default book reuses the original database file', () async {
      final fallback = await books.ensureDefaultBook();
      expect(fallback.isDefault, isTrue);
      expect(fallback.fileName, AppConstants.databaseName);
      expect((await books.activeBook()).id, fallback.id);
      expect(await books.all(), hasLength(1));
    });

    test('personal and virtual books are distinct kinds', () async {
      final personal = await books.create('My private ledger');
      expect(personal.kind, BookKind.personal);
      expect(personal.isPersonal, isTrue);

      final virtual = await books.create(
        'Family ledger',
        kind: BookKind.virtual,
      );
      expect(virtual.isVirtual, isTrue);
      expect((await books.byId(virtual.id))!.kind, BookKind.virtual);

      await books.setKind(personal.id, BookKind.virtual);
      expect((await books.byId(personal.id))!.isVirtual, isTrue);
    });

    test('books are isolated ledgers that switch without merging', () async {
      await addEntity('Personal Person');
      final business = await books.create('Business');
      expect(business.isDefault, isFalse);
      expect(business.fileName, isNot(AppConstants.databaseName));

      await books.switchTo(business);
      expect(await visibleNames(), isEmpty);
      await addEntity('Shop Keeper');

      final fallback = await books.ensureDefaultBook();
      await books.switchTo(fallback);
      expect(await visibleNames(), ['Personal Person']);

      await books.switchTo(business);
      expect(await visibleNames(), ['Shop Keeper']);
      expect((await books.activeBook()).id, business.id);
    });

    test('rename works and default book cannot be deleted', () async {
      final business = await books.create('Old name');
      await books.rename(business.id, 'New name');
      expect((await books.byId(business.id))!.name, 'New name');

      final fallback = await books.ensureDefaultBook();
      expect(
        () => books.deleteBook(fallback.id),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('deleting the active book falls back to the default book', () async {
      final temp = await books.create('Temporary');
      await books.switchTo(temp);
      await addEntity('Temp Person');
      expect((await books.activeBook()).id, temp.id);

      await books.deleteBook(temp.id);
      final active = await books.activeBook();
      expect(active.isDefault, isTrue);
      expect(await books.byId(temp.id), isNull);
      expect(await books.all(), hasLength(1));
    });
  });
}
