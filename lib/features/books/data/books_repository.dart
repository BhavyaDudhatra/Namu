import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../shared/models/book.dart';

/// Registry of ledger books, kept in a tiny separate database so any book
/// can be opened (and becomes a full NAMU database with the normal schema)
/// without moving another book's data.
class BooksRepository {
  BooksRepository({this.registryFileName = 'namu_books.db'});

  final String registryFileName;
  Database? _registry;

  Future<Database> get _db async {
    final existing = _registry;
    if (existing != null) return existing;
    final databasesPath = await getDatabasesPath();
    final db = await openDatabase(
      p.join(databasesPath, registryFileName),
      version: 3,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE books (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            file_name TEXT NOT NULL UNIQUE,
            created_at TEXT NOT NULL,
            is_default INTEGER NOT NULL DEFAULT 0 CHECK (is_default IN (0, 1)),
            wallet_id TEXT,
            kind TEXT NOT NULL DEFAULT 'personal'
              CHECK (kind IN ('personal', 'virtual'))
          )
        ''');
        await db.execute('''
          CREATE TABLE book_meta (
            setting_key TEXT PRIMARY KEY,
            setting_value TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) {
          // Wallet ID of a live-shared book (nullable; local books stay NULL).
          await db.execute('ALTER TABLE books ADD COLUMN wallet_id TEXT');
        }
        if (oldVersion < 3) {
          // Personal vs virtual book. Previously "shared" was implied by a
          // Wallet ID; backfill those rows so existing shares keep working.
          await db.execute(
            "ALTER TABLE books ADD COLUMN kind TEXT NOT NULL DEFAULT 'personal'",
          );
          await db.execute(
            "UPDATE books SET kind = 'virtual' "
            "WHERE wallet_id IS NOT NULL AND TRIM(wallet_id) <> ''",
          );
        }
      },
    );
    _registry = db;
    return db;
  }

  Future<LedgerBook> ensureDefaultBook() async {
    final db = await _db;
    final rows = await db.query('books', where: 'is_default = 1', limit: 1);
    if (rows.isNotEmpty) return LedgerBook.fromMap(rows.first);
    final id = await db.insert('books', {
      'name': 'Personal',
      'file_name': AppConstants.databaseName,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'is_default': 1,
    });
    return LedgerBook(
      id: id,
      name: 'Personal',
      fileName: AppConstants.databaseName,
      createdAt: DateTime.now(),
      isDefault: true,
    );
  }

  Future<List<LedgerBook>> all() async {
    await ensureDefaultBook();
    final db = await _db;
    final rows = await db.query(
      'books',
      orderBy: 'is_default DESC, name COLLATE NOCASE ASC, id ASC',
    );
    return rows.map(LedgerBook.fromMap).toList(growable: false);
  }

  Future<LedgerBook?> byId(int id) async {
    final db = await _db;
    final rows = await db.query('books', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return LedgerBook.fromMap(rows.first);
  }

  Future<LedgerBook> activeBook() async {
    final fallback = await ensureDefaultBook();
    final db = await _db;
    final rows = await db.query(
      'book_meta',
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: ['active_book_id'],
    );
    if (rows.isEmpty) return fallback;
    final id = int.tryParse(rows.first['setting_value'] as String? ?? '');
    if (id == null) return fallback;
    return await byId(id) ?? fallback;
  }

  Future<LedgerBook> create(
    String name, {
    BookKind kind = BookKind.personal,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Book name cannot be empty.');
    await ensureDefaultBook();
    final db = await _db;
    final fileName = 'namu_book_${DateTime.now().microsecondsSinceEpoch}.db';
    final id = await db.insert('books', {
      'name': clean,
      'file_name': fileName,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'is_default': 0,
      'kind': kind.name,
    });
    return LedgerBook(
      id: id,
      name: clean,
      fileName: fileName,
      createdAt: DateTime.now(),
      kind: kind,
    );
  }

  /// Marks a book as live-shared under [walletId] (normalized form), or
  /// clears the mark when null. Only the ID is stored — never the password.
  Future<void> setWalletId(int id, String? walletId) async {
    final clean = walletId?.trim().toUpperCase();
    final db = await _db;
    await db.update(
      'books',
      {'wallet_id': (clean == null || clean.isEmpty) ? null : clean},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Changes a book's kind without moving any of its data. Used when a
  /// personal book starts sharing (becomes virtual) or a virtual book leaves.
  Future<void> setKind(int id, BookKind kind) async {
    final db = await _db;
    await db.update(
      'books',
      {'kind': kind.name},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<LedgerBook?> byWalletId(String normalizedWalletId) async {
    final db = await _db;
    final rows = await db.query(
      'books',
      where: 'wallet_id = ?',
      whereArgs: [normalizedWalletId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LedgerBook.fromMap(rows.first);
  }

  Future<void> rename(int id, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Book name cannot be empty.');
    final db = await _db;
    await db.update('books', {'name': clean}, where: 'id = ?', whereArgs: [id]);
  }

  /// Makes [book] the active book and switches the live database to it.
  Future<void> switchTo(LedgerBook book) async {
    final db = await _db;
    await db.insert('book_meta', {
      'setting_key': 'active_book_id',
      'setting_value': '${book.id}',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await AppDatabase.instance.switchToBookFile(book.fileName);
  }

  /// Deletes a non-default book permanently (registry row + database file).
  /// If it is active, the default book becomes active first.
  Future<void> deleteBook(int id) async {
    final book = await byId(id);
    if (book == null) return;
    if (book.isDefault) {
      throw ArgumentError('The default book cannot be deleted.');
    }
    final active = await activeBook();
    if (active.id == book.id) {
      final fallback = await ensureDefaultBook();
      await switchTo(fallback);
    }
    final db = await _db;
    await db.delete('books', where: 'id = ?', whereArgs: [id]);
    final databasesPath = await getDatabasesPath();
    await deleteDatabase(p.join(databasesPath, book.fileName));
  }

  Future<void> close() async {
    await _registry?.close();
    _registry = null;
  }

  /// Test helper: clears the registry (not used by the UI).
  Future<void> clearRegistryForTesting() async {
    final db = await _db;
    await db.delete('books');
    await db.delete('book_meta');
  }
}
