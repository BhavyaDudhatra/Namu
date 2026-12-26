import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/sync_ids.dart';
import 'quick_spends.dart';

enum QuickSpendSort { manual, amountDesc, amountAsc, label }

extension QuickSpendSortX on QuickSpendSort {
  String get label => switch (this) {
    QuickSpendSort.manual => 'Custom order',
    QuickSpendSort.amountDesc => 'Amount: high to low',
    QuickSpendSort.amountAsc => 'Amount: low to high',
    QuickSpendSort.label => 'Name A–Z',
  };
}

class QuickSpendListArgs {
  const QuickSpendListArgs({
    this.query = '',
    this.sort = QuickSpendSort.manual,
  });

  final String query;
  final QuickSpendSort sort;

  @override
  bool operator ==(Object other) =>
      other is QuickSpendListArgs && other.query == query && other.sort == sort;

  @override
  int get hashCode => Object.hash(query, sort);
}

/// CRUD for persisted quick spends.
///
/// Deleting is a soft delete so the built-in presets are never resurrected by
/// the idempotent seed step. No financial totals are stored here: the amount
/// is only a form prefill and a sortable/filterable preference in integer paise.
class QuickSpendRepository {
  QuickSpendRepository(this._database);

  final AppDatabase _database;

  /// Optional hook fired after a successful mutation. The app wires this to
  /// shared-book auto-sync so quick-spend changes reach other phones sharing
  /// a virtual book; null = no hook (personal books sync nothing anyway).
  void Function()? onDataMutated;

  static const String table = 'quick_spends';

  static Future<void> seedDefaults(DatabaseExecutor db) async {
    final now = DateTime.now().toUtc().toIso8601String();
    var order = 0;
    for (final preset in quickSpendPresets) {
      await db.insert(table, {
        // Deterministic identity: the same built-in item seeded on any
        // phone carries the same sync_id, so phones sharing a virtual book
        // converge on ONE item instead of inserting duplicate-label copies
        // (which violated UNIQUE(label) on first sync).
        'sync_id': presetSyncId(preset.label),
        'label': preset.label,
        'description': preset.description,
        'icon_name': preset.iconName,
        'amount_paise': 0,
        'sort_order': order++,
        'is_deleted': 0,
        'created_at': now,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  /// Stable sync ID for a built-in preset, derived only from its label so
  /// every install seeds the identical identity (see [seedDefaults]).
  static String presetSyncId(String label) =>
      'preset-${label.trim().toLowerCase()}';

  Future<void> ensureSeeded() async {
    final db = await _database.database;
    await seedDefaults(db);
  }

  Future<List<QuickSpend>> all({
    String query = '',
    QuickSpendSort sort = QuickSpendSort.manual,
  }) async {
    await ensureSeeded();
    final db = await _database.database;
    final search = query.trim();
    final where = <String>['is_deleted = 0'];
    final args = <Object?>[];
    if (search.isNotEmpty) {
      final like = '%$search%';
      where.add(
        '(label COLLATE NOCASE LIKE ? OR description COLLATE NOCASE LIKE ?)',
      );
      args.addAll([like, like]);
    }
    final orderBy = switch (sort) {
      QuickSpendSort.manual => 'sort_order ASC, id ASC',
      QuickSpendSort.amountDesc =>
        'amount_paise DESC, label COLLATE NOCASE ASC',
      QuickSpendSort.amountAsc => 'amount_paise ASC, label COLLATE NOCASE ASC',
      QuickSpendSort.label => 'label COLLATE NOCASE ASC, id ASC',
    };
    final rows = await db.query(
      table,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: orderBy,
    );
    return [for (final row in rows) QuickSpend.fromMap(row)];
  }

  Future<QuickSpend?> getById(int id) async {
    final db = await _database.database;
    final rows = await db.query(
      table,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return QuickSpend.fromMap(rows.first);
  }

  Future<int> create({
    required String label,
    required String description,
    required String iconName,
    required int amountPaise,
  }) async {
    final values = _values(
      label: label,
      description: description,
      iconName: iconName,
      amountPaise: amountPaise,
    );
    final db = await _database.database;
    final createdId = await db.transaction<int>((txn) async {
      await _rejectDuplicateLabel(txn, values['label'] as String);
      final nextOrder =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COALESCE(MAX(sort_order), -1) + 1 FROM $table '
              'WHERE is_deleted = 0',
            ),
          ) ??
          0;
      final now = DateTime.now().toUtc().toIso8601String();
      return txn.insert(table, {
        ...values,
        'sync_id': SyncIds.newSyncId(),
        'sort_order': nextOrder,
        'is_deleted': 0,
        'created_at': now,
        'updated_at': now,
      });
    });
    onDataMutated?.call();
    return createdId;
  }

  Future<void> update({
    required int id,
    required String label,
    required String description,
    required String iconName,
    required int amountPaise,
  }) async {
    final values = _values(
      label: label,
      description: description,
      iconName: iconName,
      amountPaise: amountPaise,
    );
    final db = await _database.database;
    await db.transaction<void>((txn) async {
      final existing = await txn.query(
        table,
        columns: ['id', 'label', 'description'],
        where: 'id = ? AND is_deleted = 0',
        whereArgs: [id],
        limit: 1,
      );
      if (existing.isEmpty) {
        throw ArgumentError('That quick spend no longer exists.');
      }
      await _rejectDuplicateLabel(
        txn,
        values['label'] as String,
        excludeId: id,
      );
      final oldLabel = (existing.first['label'] as String?) ?? '';
      final oldDescription = (existing.first['description'] as String?) ?? '';
      final newLabel = values['label'] as String;
      var newDescription = values['description'] as String;
      // Renaming only the Name follows through to the note when the note was
      // still the old name (the common case): the note is the transaction
      // title, so a label rename must not leave entries titled with the old
      // name. A deliberately different note is left alone.
      if (newDescription == oldDescription &&
          oldDescription.trim().toLowerCase() ==
              oldLabel.trim().toLowerCase() &&
          newLabel.trim().toLowerCase() != oldLabel.trim().toLowerCase()) {
        newDescription = newLabel;
      }
      final now = DateTime.now().toUtc().toIso8601String();
      await txn.update(
        table,
        {...values, 'description': newDescription, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [id],
      );
      // Entries already recorded from this quick spend carry its old note as
      // their title; rename them too (General entries only — quick spends
      // always record against General) so the transaction page shows the
      // new name everywhere. updated_at moves so the change syncs.
      if (newDescription != oldDescription &&
          oldDescription.trim().isNotEmpty) {
        final generalRows = await txn.query(
          'entities',
          columns: ['id'],
          where: "LOWER(TRIM(name)) = 'general' AND type = 'person'",
        );
        if (generalRows.isNotEmpty) {
          final placeholders = List.filled(generalRows.length, '?').join(',');
          await txn.rawUpdate(
            'UPDATE transactions SET description = ?, updated_at = ? '
            'WHERE deleted_at IS NULL AND entity_id IN ($placeholders) '
            "AND LOWER(TRIM(COALESCE(description, ''))) = LOWER(TRIM(?))",
            [
              newDescription,
              now,
              for (final row in generalRows) (row['id'] as num).toInt(),
              oldDescription,
            ],
          );
        }
      }
    });
    onDataMutated?.call();
  }

  Future<void> delete(int id) async {
    final db = await _database.database;
    final changed = await db.update(
      table,
      {'is_deleted': 1, 'updated_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [id],
    );
    if (changed > 0) onDataMutated?.call();
  }

  /// Called after a quick-spend transaction is saved, so the next tap starts
  /// with the amount the user actually entered.
  Future<void> rememberAmount(int id, int amountPaise) async {
    if (amountPaise <= 0) return;
    final db = await _database.database;
    final changed = await db.update(
      table,
      {
        'amount_paise': amountPaise,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [id],
    );
    if (changed > 0) onDataMutated?.call();
  }

  Map<String, Object?> _values({
    required String label,
    required String description,
    required String iconName,
    required int amountPaise,
  }) {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty) {
      throw ArgumentError('Quick spend name cannot be empty.');
    }
    if (cleanLabel.length > 40) {
      throw ArgumentError('Quick spend name must be 40 characters or fewer.');
    }
    if (amountPaise < 0 || amountPaise > AppConstants.maxAmountPaise) {
      throw ArgumentError('Enter a valid quick spend amount.');
    }
    final cleanDescription = description.trim().isEmpty
        ? cleanLabel
        : description.trim();
    return {
      'label': cleanLabel,
      'description': cleanDescription,
      'icon_name': QuickSpendIcons.isValid(iconName)
          ? iconName
          : QuickSpendIcons.fallbackKey,
      'amount_paise': amountPaise,
    };
  }

  Future<void> _rejectDuplicateLabel(
    DatabaseExecutor db,
    String label, {
    int? excludeId,
  }) async {
    final where = excludeId == null
        ? 'label COLLATE NOCASE = ?'
        : 'label COLLATE NOCASE = ? AND id != ?';
    final args = excludeId == null ? [label] : [label, excludeId];
    final rows = await db.query(
      table,
      columns: ['id'],
      where: where,
      whereArgs: args,
      limit: 1,
    );
    if (rows.isNotEmpty) {
      throw ArgumentError('A quick spend named "$label" already exists.');
    }
  }
}
