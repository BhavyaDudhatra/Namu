import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_date.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/transaction_template.dart';
import '../../activity/data/activity_log_repository.dart';
import 'transaction_repository.dart';

/// CRUD for reusable transaction templates.
///
/// Templates never hold a balance, transaction id, attachment or settlement
/// allocation. Creating, editing, duplicating or deleting one has no effect on
/// any financial total.
class TemplateRepository {
  TemplateRepository(this._database, this._transactions, this._activity);

  final AppDatabase _database;
  final TransactionRepository _transactions;
  final ActivityLogRepository _activity;

  static const String _select = '''
    SELECT tt.*, e.name AS entity_name, e.type AS entity_type,
      c.name AS category_name
    FROM transaction_templates tt
    JOIN entities e ON e.id = tt.entity_id
    LEFT JOIN categories c ON c.id = tt.category_id
  ''';

  Future<List<TransactionTemplate>> all({String query = ''}) async {
    final db = await _database.database;
    final where = <String>[];
    final args = <Object?>[];
    final search = query.trim();
    if (search.isNotEmpty) {
      final like = '%$search%';
      where.add(
        '(tt.name LIKE ? COLLATE NOCASE '
        'OR e.name LIKE ? COLLATE NOCASE '
        'OR tt.description LIKE ? COLLATE NOCASE '
        'OR tt.location LIKE ? COLLATE NOCASE '
        'OR tt.payment_mode LIKE ? COLLATE NOCASE '
        'OR c.name LIKE ? COLLATE NOCASE '
        'OR EXISTS (SELECT 1 FROM template_tags tlink '
        'JOIN tags tg ON tg.id = tlink.tag_id '
        'WHERE tlink.template_id = tt.id '
        'AND tg.name LIKE ? COLLATE NOCASE))',
      );
      args.addAll(List<Object?>.filled(7, like));
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await db.rawQuery(
      '$_select $whereSql ORDER BY tt.name COLLATE NOCASE ASC, tt.id DESC',
      args,
    );
    final result = <TransactionTemplate>[];
    for (final row in rows) {
      final id = (row['id'] as num).toInt();
      result.add(
        TransactionTemplate.fromJoinedMap(
          row,
          tagIds: await _tagIds(db, id),
          tagNames: await _tagNames(db, id),
        ),
      );
    }
    return result;
  }

  Future<TransactionTemplate?> getById(int id) async {
    final db = await _database.database;
    final rows = await db.rawQuery('$_select WHERE tt.id = ? LIMIT 1', [id]);
    if (rows.isEmpty) return null;
    return TransactionTemplate.fromJoinedMap(
      rows.first,
      tagIds: await _tagIds(db, id),
      tagNames: await _tagNames(db, id),
    );
  }

  Future<int> create({
    required String name,
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    required String paymentModeKey,
    String transactionTime = '09:00',
    String? description,
    String? location,
    bool isRecoverable = true,
    bool isRepayable = false,
    DateTime? dueDate,
    DateTime? expectedReturnDate,
    int? categoryId,
    List<int> tagIds = const [],
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Template name cannot be empty.');
    }
    if (amountPaise <= 0) {
      throw ArgumentError('Template amount must be greater than zero.');
    }
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final cleanName = await _uniqueName(db, name);
    final recoverable = type == TransactionType.send && isRecoverable;
    final repayable = type == TransactionType.receive && isRepayable;
    final obligation = recoverable || repayable;
    return db.transaction<int>((txn) async {
      final id = await txn.insert('transaction_templates', {
        'name': cleanName,
        'entity_id': entityId,
        'transaction_type': type.name,
        'amount_paise': amountPaise,
        'payment_mode': paymentModeKey.trim(),
        'transaction_time': transactionTime,
        'description': _nullIfEmpty(description),
        'location': _nullIfEmpty(location),
        'is_recoverable': recoverable ? 1 : 0,
        'is_repayable': repayable ? 1 : 0,
        'due_date': !obligation || dueDate == null
            ? null
            : AppDate.isoDate(dueDate),
        'expected_return_date': !obligation || expectedReturnDate == null
            ? null
            : AppDate.isoDate(expectedReturnDate),
        'category_id': categoryId,
        'created_at': now,
        'updated_at': now,
      });
      await _replaceTags(txn, id, tagIds);
      await _activity.log(
        action: 'template.created',
        entityId: entityId,
        description: 'Created transaction template #$id ($cleanName)',
        executor: txn,
      );
      return id;
    });
  }

  Future<void> update({
    required int id,
    required String name,
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    required String paymentModeKey,
    String transactionTime = '09:00',
    String? description,
    String? location,
    bool isRecoverable = true,
    bool isRepayable = false,
    DateTime? dueDate,
    DateTime? expectedReturnDate,
    int? categoryId,
    List<int> tagIds = const [],
  }) async {
    if (name.trim().isEmpty) {
      throw ArgumentError('Template name cannot be empty.');
    }
    if (amountPaise <= 0) {
      throw ArgumentError('Template amount must be greater than zero.');
    }
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final cleanName = await _uniqueName(db, name, excludeId: id);
    final recoverable = type == TransactionType.send && isRecoverable;
    final repayable = type == TransactionType.receive && isRepayable;
    final obligation = recoverable || repayable;
    await db.transaction((txn) async {
      await txn.update(
        'transaction_templates',
        {
          'name': cleanName,
          'entity_id': entityId,
          'transaction_type': type.name,
          'amount_paise': amountPaise,
          'payment_mode': paymentModeKey.trim(),
          'transaction_time': transactionTime,
          'description': _nullIfEmpty(description),
          'location': _nullIfEmpty(location),
          'is_recoverable': recoverable ? 1 : 0,
          'is_repayable': repayable ? 1 : 0,
          'due_date': !obligation || dueDate == null
              ? null
              : AppDate.isoDate(dueDate),
          'expected_return_date': !obligation || expectedReturnDate == null
              ? null
              : AppDate.isoDate(expectedReturnDate),
          'category_id': categoryId,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await _replaceTags(txn, id, tagIds);
      await _activity.log(
        action: 'template.updated',
        entityId: entityId,
        description: 'Updated transaction template #$id ($cleanName)',
        executor: txn,
      );
    });
  }

  Future<void> rename(int id, String name) async {
    final template = await getById(id);
    if (template == null) return;
    await update(
      id: id,
      name: name,
      entityId: template.entityId,
      type: template.type,
      amountPaise: template.amountPaise,
      paymentModeKey: template.paymentModeKey,
      transactionTime: template.transactionTime,
      description: template.description,
      location: template.location,
      isRecoverable: template.isRecoverable,
      isRepayable: template.isRepayable,
      dueDate: template.dueDate,
      expectedReturnDate: template.expectedReturnDate,
      categoryId: template.categoryId,
      tagIds: template.tagIds,
    );
  }

  Future<int> duplicate(int id) async {
    final template = await getById(id);
    if (template == null) {
      throw ArgumentError('Template not found.');
    }
    return create(
      name: '${template.name} (copy)',
      entityId: template.entityId,
      type: template.type,
      amountPaise: template.amountPaise,
      paymentModeKey: template.paymentModeKey,
      transactionTime: template.transactionTime,
      description: template.description,
      location: template.location,
      isRecoverable: template.isRecoverable,
      isRepayable: template.isRepayable,
      dueDate: template.dueDate,
      expectedReturnDate: template.expectedReturnDate,
      categoryId: template.categoryId,
      tagIds: template.tagIds,
    );
  }

  Future<void> delete(int id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete(
        'transaction_templates',
        where: 'id = ?',
        whereArgs: [id],
      );
      await _activity.log(
        action: 'template.deleted',
        description: 'Deleted transaction template #$id',
        executor: txn,
      );
    });
  }

  /// Converts an existing transaction into a template. No attachment,
  /// settlement link or old transaction id is carried over.
  Future<int> createFromTransaction(
    LedgerTransaction transaction, {
    String? name,
  }) async {
    final label = transaction.description?.trim().isNotEmpty == true
        ? transaction.description!.trim()
        : transaction.type.sentenceLabel;
    return create(
      name: name ?? '$label — ${transaction.entityName}',
      entityId: transaction.entityId,
      type: transaction.type,
      amountPaise: transaction.amountPaise,
      paymentModeKey: transaction.paymentModeStorageKey,
      transactionTime: transaction.time,
      description: transaction.description,
      location: transaction.location,
      isRecoverable: transaction.isRecoverable,
      isRepayable: transaction.isRepayable,
      dueDate: transaction.dueDate,
      expectedReturnDate: transaction.expectedReturnDate,
      categoryId: transaction.categoryId,
      tagIds: transaction.tags
          .where((tag) => tag.id != null)
          .map((tag) => tag.id!)
          .toList(),
    );
  }

  /// Creates a brand-new transaction from a template. The UI normally opens
  /// the editable form instead; this method is the direct, testable path and
  /// is equally careful not to reuse ids, files or allocation rows.
  Future<int> createTransactionFromTemplate(
    int templateId, {
    DateTime? date,
    String? time,
  }) async {
    final template = await getById(templateId);
    if (template == null) {
      throw ArgumentError('Template not found.');
    }
    return _transactions.create(
      entityId: template.entityId,
      type: template.type,
      amountPaise: template.amountPaise,
      paymentModeKey: template.paymentModeKey,
      date: date ?? AppDate.today(),
      time: time ?? template.transactionTime,
      description: template.description,
      location: template.location,
      isRecoverable: template.isRecoverable,
      isRepayable: template.isRepayable,
      dueDate: template.dueDate,
      expectedReturnDate: template.expectedReturnDate,
      categoryId: template.categoryId,
      tagIds: template.tagIds,
    );
  }

  Future<String> _uniqueName(
    DatabaseExecutor db,
    String rawName, {
    int? excludeId,
  }) async {
    final base = rawName.trim();
    var candidate = base;
    for (var suffix = 2; suffix < 1000; suffix++) {
      final rows = await db.query(
        'transaction_templates',
        columns: ['id'],
        where: excludeId == null
            ? 'name = ? COLLATE NOCASE'
            : 'name = ? COLLATE NOCASE AND id <> ?',
        whereArgs: excludeId == null ? [candidate] : [candidate, excludeId],
        limit: 1,
      );
      if (rows.isEmpty) return candidate;
      candidate = '$base ($suffix)';
    }
    return '$base (${DateTime.now().microsecondsSinceEpoch})';
  }

  Future<List<int>> _tagIds(DatabaseExecutor db, int templateId) async {
    final rows = await db.query(
      'template_tags',
      columns: ['tag_id'],
      where: 'template_id = ?',
      whereArgs: [templateId],
      orderBy: 'tag_id ASC',
    );
    return rows.map((row) => (row['tag_id'] as num).toInt()).toList();
  }

  Future<List<String>> _tagNames(DatabaseExecutor db, int templateId) async {
    final rows = await db.rawQuery(
      'SELECT tg.name FROM template_tags tlink '
      'JOIN tags tg ON tg.id = tlink.tag_id '
      'WHERE tlink.template_id = ? ORDER BY tg.name COLLATE NOCASE ASC',
      [templateId],
    );
    return rows.map((row) => (row['name'] as String?) ?? '').toList();
  }

  Future<void> _replaceTags(
    DatabaseExecutor txn,
    int templateId,
    List<int> tagIds,
  ) async {
    await txn.delete(
      'template_tags',
      where: 'template_id = ?',
      whereArgs: [templateId],
    );
    final unique = tagIds.toSet().toList()..sort();
    for (final tagId in unique) {
      await txn.insert('template_tags', {
        'template_id': templateId,
        'tag_id': tagId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  static String? _nullIfEmpty(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
