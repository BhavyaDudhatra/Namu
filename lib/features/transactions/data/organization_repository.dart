import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/models/organization.dart';
import '../../activity/data/activity_log_repository.dart';

/// CRUD for user-defined categories and tags. These labels never affect
/// balances; they only group and filter existing transactions.
class OrganizationRepository {
  OrganizationRepository(this._database, this._activity);

  final AppDatabase _database;
  final ActivityLogRepository _activity;

  // ---------------------------------------------------------------- categories

  Future<List<TransactionCategory>> categories({
    bool includeArchived = true,
  }) async {
    final db = await _database.database;
    final rows = await db.query(
      'categories',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'is_archived ASC, name COLLATE NOCASE ASC',
    );
    return rows.map(TransactionCategory.fromMap).toList();
  }

  Future<TransactionCategory?> category(int id) async {
    final db = await _database.database;
    final rows = await db.query(
      'categories',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : TransactionCategory.fromMap(rows.first);
  }

  Future<TransactionCategory?> categoryByName(String name) async {
    final db = await _database.database;
    final rows = await db.query(
      'categories',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [name.trim()],
      limit: 1,
    );
    return rows.isEmpty ? null : TransactionCategory.fromMap(rows.first);
  }

  Future<int> createCategory(
    String name, {
    int? colorValue,
    bool isArchived = false,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Category name cannot be empty.');
    final now = DateTime.now().toUtc().toIso8601String();
    final db = await _database.database;
    try {
      return await db.transaction<int>((txn) async {
        final id = await txn.insert('categories', {
          'name': clean,
          'color_value': colorValue ?? OrganizationColors.forName(clean),
          'is_archived': isArchived ? 1 : 0,
          'created_at': now,
          'updated_at': now,
        });
        await _activity.log(
          action: 'category.created',
          description: 'Created category $clean',
          executor: txn,
        );
        return id;
      });
    } on DatabaseException {
      throw ArgumentError('A category named "$clean" already exists.');
    }
  }

  Future<void> updateCategory(TransactionCategory category) async {
    final clean = category.name.trim();
    if (clean.isEmpty) throw ArgumentError('Category name cannot be empty.');
    final id = category.id;
    if (id == null) throw ArgumentError('Category must have an id.');
    final now = DateTime.now().toUtc().toIso8601String();
    final db = await _database.database;
    try {
      await db.transaction((txn) async {
        await txn.update(
          'categories',
          {
            'name': clean,
            'color_value':
                category.colorValue ?? OrganizationColors.forName(clean),
            'is_archived': category.isArchived ? 1 : 0,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await _activity.log(
          action: 'category.updated',
          description: 'Updated category #$id',
          executor: txn,
        );
      });
    } on DatabaseException {
      throw ArgumentError('A category named "$clean" already exists.');
    }
  }

  /// Deleting a category keeps every transaction; its `category_id` becomes
  /// NULL through the foreign key.
  Future<void> deleteCategory(int id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
      await _activity.log(
        action: 'category.deleted',
        description: 'Deleted category #$id',
        executor: txn,
      );
    });
  }

  Future<int> findOrCreateCategory(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Category name cannot be empty.');
    final existing = await categoryByName(clean);
    if (existing != null) {
      if (existing.isArchived) {
        await updateCategory(
          TransactionCategory.fromMap({...existing.toMap(), 'is_archived': 0}),
        );
      }
      return existing.id!;
    }
    return createCategory(clean);
  }

  // --------------------------------------------------------------------- tags

  Future<List<TransactionTag>> tags() async {
    final db = await _database.database;
    final rows = await db.query('tags', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(TransactionTag.fromMap).toList();
  }

  Future<TransactionTag?> tag(int id) async {
    final db = await _database.database;
    final rows = await db.query(
      'tags',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : TransactionTag.fromMap(rows.first);
  }

  Future<TransactionTag?> tagByName(String name) async {
    final db = await _database.database;
    final rows = await db.query(
      'tags',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [name.trim()],
      limit: 1,
    );
    return rows.isEmpty ? null : TransactionTag.fromMap(rows.first);
  }

  Future<int> createTag(String name, {int? colorValue}) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Tag name cannot be empty.');
    final now = DateTime.now().toUtc().toIso8601String();
    final db = await _database.database;
    try {
      return await db.transaction<int>((txn) async {
        final id = await txn.insert('tags', {
          'name': clean,
          'color_value': colorValue ?? OrganizationColors.forName(clean),
          'created_at': now,
        });
        await _activity.log(
          action: 'tag.created',
          description: 'Created tag $clean',
          executor: txn,
        );
        return id;
      });
    } on DatabaseException {
      throw ArgumentError('A tag named "$clean" already exists.');
    }
  }

  Future<void> updateTag(TransactionTag tag) async {
    final clean = tag.name.trim();
    if (clean.isEmpty) throw ArgumentError('Tag name cannot be empty.');
    final id = tag.id;
    if (id == null) throw ArgumentError('Tag must have an id.');
    final db = await _database.database;
    try {
      await db.transaction((txn) async {
        await txn.update(
          'tags',
          {
            'name': clean,
            'color_value': tag.colorValue ?? OrganizationColors.forName(clean),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await _activity.log(
          action: 'tag.updated',
          description: 'Updated tag #$id',
          executor: txn,
        );
      });
    } on DatabaseException {
      throw ArgumentError('A tag named "$clean" already exists.');
    }
  }

  /// Deleting a tag removes only its links; transactions remain untouched.
  Future<void> deleteTag(int id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete('tags', where: 'id = ?', whereArgs: [id]);
      await _activity.log(
        action: 'tag.deleted',
        description: 'Deleted tag #$id',
        executor: txn,
      );
    });
  }

  Future<int> findOrCreateTag(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Tag name cannot be empty.');
    final existing = await tagByName(clean);
    return existing?.id ?? await createTag(clean);
  }

  // ------------------------------------------------------------------- linking

  /// Writes the tag links for a transaction. Called inside the transaction
  /// repository's own database transaction so links and entries commit together.
  static Future<void> replaceTags(
    DatabaseExecutor executor,
    int transactionId,
    Iterable<int> tagIds,
  ) async {
    await executor.delete(
      'transaction_tags',
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
    );
    final seen = <int>{};
    for (final tagId in tagIds) {
      if (!seen.add(tagId)) continue;
      await executor.insert('transaction_tags', {
        'transaction_id': transactionId,
        'tag_id': tagId,
      });
    }
  }

  Future<Map<int, List<TransactionTag>>> tagsForTransactions(
    Iterable<int> transactionIds,
  ) async {
    final ids = transactionIds.toSet().toList();
    final result = <int, List<TransactionTag>>{
      for (final id in ids) id: <TransactionTag>[],
    };
    if (ids.isEmpty) return result;
    final db = await _database.database;
    final marks = List.filled(ids.length, '?').join(', ');
    final rows = await db.rawQuery(
      'SELECT tt.transaction_id, t.* FROM transaction_tags tt '
      'JOIN tags t ON t.id = tt.tag_id '
      'WHERE tt.transaction_id IN ($marks) '
      'ORDER BY t.name COLLATE NOCASE ASC',
      ids,
    );
    for (final row in rows) {
      final transactionId = (row['transaction_id'] as num).toInt();
      result
          .putIfAbsent(transactionId, () => <TransactionTag>[])
          .add(TransactionTag.fromMap(row));
    }
    return result;
  }

  Future<List<TransactionTag>> tagsForTransaction(int transactionId) async {
    final map = await tagsForTransactions([transactionId]);
    return map[transactionId] ?? const [];
  }

  /// Adds tag links to many transactions without duplicating existing links.
  /// Returns how many new links were created. Money is never affected.
  Future<int> addTagsToMany(
    Iterable<int> transactionIds,
    Iterable<int> tagIds,
  ) async {
    final transactions = transactionIds.toSet().toList(growable: false);
    final tags = tagIds.toSet().toList(growable: false);
    if (transactions.isEmpty || tags.isEmpty) return 0;
    final db = await _database.database;
    return db.transaction<int>((txn) async {
      final marks = List.filled(transactions.length, '?').join(', ');
      final liveRows = await txn.rawQuery(
        'SELECT id FROM transactions '
        'WHERE id IN ($marks) AND deleted_at IS NULL',
        transactions,
      );
      final liveIds = liveRows.map((row) => (row['id'] as num).toInt()).toSet();
      var inserted = 0;
      for (final transactionId in transactions.where(liveIds.contains)) {
        for (final tagId in tags) {
          final rowId = await txn.insert('transaction_tags', {
            'transaction_id': transactionId,
            'tag_id': tagId,
          }, conflictAlgorithm: ConflictAlgorithm.ignore);
          if (rowId > 0) inserted++;
        }
      }
      if (inserted > 0) {
        await _activity.log(
          action: 'transaction.bulk_tag',
          description:
              'Added ${tags.length} tag(s) to ${transactions.length} transactions',
          executor: txn,
        );
      }
      return inserted;
    });
  }

  Future<void> deleteTransactionLinks(int transactionId) async {
    final db = await _database.database;
    await db.delete(
      'transaction_tags',
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
    );
  }
}
