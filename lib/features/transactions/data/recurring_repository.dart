import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_date.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/recurring_rule.dart';
import '../../activity/data/activity_log_repository.dart';
import 'transaction_repository.dart';

class RecurringRepository {
  RecurringRepository(this._database, this._transactions, this._activity);
  final AppDatabase _database;
  // ignore: unused_field - kept for constructor compatibility/future use
  final TransactionRepository _transactions;
  final ActivityLogRepository _activity;

  static const _select = '''
    SELECT r.*, e.name AS entity_name, e.type AS entity_type,
      c.name AS category_name
    FROM recurring_rules r
    JOIN entities e ON e.id = r.entity_id
    LEFT JOIN categories c ON c.id = r.category_id
  ''';

  Future<List<RecurringRule>> all({RecurrenceStatus? status}) async {
    final db = await _database.database;
    final where = status == null ? '' : 'WHERE r.status = ?';
    final args = status == null ? <Object?>[] : <Object?>[status.name];
    final rows = await db.rawQuery(
      '$_select $where ORDER BY r.next_due_date ASC, r.id DESC',
      args,
    );
    final result = <RecurringRule>[];
    for (final row in rows) {
      final id = (row['id'] as num).toInt();
      result.add(
        RecurringRule.fromJoinedMap(
          row,
          tagIds: await _tagIds(db, id),
          tagNames: await _tagNames(db, id),
        ),
      );
    }
    return result;
  }

  Future<RecurringRule?> getById(int id) async {
    final db = await _database.database;
    final rows = await db.rawQuery('$_select WHERE r.id = ? LIMIT 1', [id]);
    if (rows.isEmpty) return null;
    return RecurringRule.fromJoinedMap(
      rows.first,
      tagIds: await _tagIds(db, id),
      tagNames: await _tagNames(db, id),
    );
  }

  Future<int> create({
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    required String paymentModeKey,
    required RecurrenceFrequency frequency,
    required int interval,
    required DateTime startDate,
    DateTime? endDate,
    DateTime? nextDueDate,
    bool autoCreate = false,
    String? description,
    String? location,
    bool isRecoverable = true,
    bool isRepayable = false,
    int? categoryId,
    List<int> tagIds = const [],
  }) async {
    if (amountPaise <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    if (interval <= 0) throw ArgumentError('Interval must be at least 1.');
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final start = AppDate.dateOnly(startDate);
    final next = AppDate.dateOnly(nextDueDate ?? startDate);
    return db.transaction<int>((txn) async {
      final id = await txn.insert('recurring_rules', {
        'entity_id': entityId,
        'transaction_type': type.name,
        'amount_paise': amountPaise,
        'payment_mode': paymentModeKey,
        'frequency': frequency.name,
        'interval_count': interval,
        'start_date': AppDate.isoDate(start),
        'end_date': endDate == null
            ? null
            : AppDate.isoDate(AppDate.dateOnly(endDate)),
        'next_due_date': AppDate.isoDate(next),
        'status': RecurrenceStatus.active.name,
        'auto_create': autoCreate ? 1 : 0,
        'description': _nullIfEmpty(description),
        'location': _nullIfEmpty(location),
        'is_recoverable': type == TransactionType.send
            ? (isRecoverable ? 1 : 0)
            : 1,
        'is_repayable': type == TransactionType.receive && isRepayable ? 1 : 0,
        'category_id': categoryId,
        'last_generated_date': null,
        'created_at': now,
        'updated_at': now,
      });
      await _replaceTags(txn, id, tagIds);
      await _activity.log(
        action: 'recurring.created',
        entityId: entityId,
        description: 'Created recurring ${type.label.toLowerCase()} rule #$id',
        executor: txn,
      );
      return id;
    });
  }

  Future<void> update({
    required int id,
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    required String paymentModeKey,
    required RecurrenceFrequency frequency,
    required int interval,
    required DateTime startDate,
    DateTime? endDate,
    required DateTime nextDueDate,
    required RecurrenceStatus status,
    required bool autoCreate,
    String? description,
    String? location,
    bool isRecoverable = true,
    bool isRepayable = false,
    int? categoryId,
    List<int> tagIds = const [],
  }) async {
    if (amountPaise <= 0) {
      throw ArgumentError('Amount must be greater than zero.');
    }
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        'recurring_rules',
        {
          'entity_id': entityId,
          'transaction_type': type.name,
          'amount_paise': amountPaise,
          'payment_mode': paymentModeKey,
          'frequency': frequency.name,
          'interval_count': interval,
          'start_date': AppDate.isoDate(AppDate.dateOnly(startDate)),
          'end_date': endDate == null
              ? null
              : AppDate.isoDate(AppDate.dateOnly(endDate)),
          'next_due_date': AppDate.isoDate(AppDate.dateOnly(nextDueDate)),
          'status': status.name,
          'auto_create': autoCreate ? 1 : 0,
          'description': _nullIfEmpty(description),
          'location': _nullIfEmpty(location),
          'is_recoverable': type == TransactionType.send
              ? (isRecoverable ? 1 : 0)
              : 1,
          'is_repayable': type == TransactionType.receive && isRepayable
              ? 1
              : 0,
          'category_id': categoryId,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await _replaceTags(txn, id, tagIds);
      await _activity.log(
        action: 'recurring.updated',
        entityId: entityId,
        description: 'Updated recurring rule #$id',
        executor: txn,
      );
    });
  }

  Future<void> setStatus(int id, RecurrenceStatus status) async {
    final db = await _database.database;
    await db.update(
      'recurring_rules',
      {
        'status': status.name,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete('recurring_rules', where: 'id = ?', whereArgs: [id]);
      await _activity.log(
        action: 'recurring.deleted',
        description: 'Deleted recurring rule #$id',
        executor: txn,
      );
    });
  }

  Future<List<RecurringOccurrence>> occurrencesForRule(int ruleId) async {
    final db = await _database.database;
    final rows = await db.query(
      'recurring_occurrences',
      where: 'rule_id = ?',
      whereArgs: [ruleId],
      orderBy: 'scheduled_date DESC, id DESC',
    );
    return rows.map(RecurringOccurrence.fromMap).toList();
  }

  /// Creates pending occurrences for due dates up to [today] (idempotent),
  /// and auto-generates transactions for rules with autoCreate enabled.
  /// Returns number of transactions generated.
  Future<int> processDue({DateTime? today}) async {
    final now = AppDate.dateOnly(today ?? DateTime.now());
    final db = await _database.database;
    final rules = await all(status: RecurrenceStatus.active);
    var generated = 0;
    for (final rule in rules) {
      if (rule.id == null) continue;
      var due = AppDate.dateOnly(rule.nextDueDate);
      final end = rule.endDate == null ? null : AppDate.dateOnly(rule.endDate!);
      // cap to avoid runaway loops
      for (var i = 0; i < 366 && !due.isAfter(now); i++) {
        if (end != null && due.isAfter(end)) break;
        final existing = await db.query(
          'recurring_occurrences',
          where: 'rule_id = ? AND scheduled_date = ?',
          whereArgs: [rule.id, AppDate.isoDate(due)],
          limit: 1,
        );
        if (existing.isEmpty) {
          await db.insert('recurring_occurrences', {
            'rule_id': rule.id,
            'scheduled_date': AppDate.isoDate(due),
            'status': RecurrenceOccurrenceStatus.pending.name,
            'generated_transaction_id': null,
            'created_at': DateTime.now().toUtc().toIso8601String(),
            'processed_at': null,
          });
        }
        final occRows = await db.query(
          'recurring_occurrences',
          where: 'rule_id = ? AND scheduled_date = ?',
          whereArgs: [rule.id, AppDate.isoDate(due)],
          limit: 1,
        );
        final occ = occRows.isEmpty
            ? null
            : RecurringOccurrence.fromMap(occRows.first);
        if (rule.autoCreate &&
            occ != null &&
            occ.status == RecurrenceOccurrenceStatus.pending) {
          final did = await generateOccurrence(
            occurrenceId: occ.id!,
            rule: rule,
            scheduledDate: due,
          );
          if (did) generated++;
        }
        due = nextDate(due, rule.frequency, rule.interval);
      }
      // Advance next due date past today/last processed.
      var next = AppDate.dateOnly(rule.nextDueDate);
      for (var i = 0; i < 500; i++) {
        if (next.isAfter(now)) break;
        final occ = await db.query(
          'recurring_occurrences',
          where: 'rule_id = ? AND scheduled_date = ? AND status != ?',
          whereArgs: [
            rule.id,
            AppDate.isoDate(next),
            RecurrenceOccurrenceStatus.pending.name,
          ],
          limit: 1,
        );
        if (occ.isEmpty) {
          // pending exists (manual) - keep next at this date
          break;
        }
        next = nextDate(next, rule.frequency, rule.interval);
      }
      await db.update(
        'recurring_rules',
        {
          'next_due_date': AppDate.isoDate(next),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [rule.id],
      );
    }
    return generated;
  }

  Future<bool> generateOccurrence({
    required int occurrenceId,
    required RecurringRule rule,
    required DateTime scheduledDate,
  }) async {
    final db = await _database.database;
    return db.transaction<bool>((txn) async {
      final rows = await txn.query(
        'recurring_occurrences',
        where: 'id = ?',
        whereArgs: [occurrenceId],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final occ = RecurringOccurrence.fromMap(rows.first);
      if (occ.status != RecurrenceOccurrenceStatus.pending) return false;
      // Idempotency guard: if a transaction was already linked, mark generated.
      if (occ.generatedTransactionId != null) {
        await txn.update(
          'recurring_occurrences',
          {
            'status': RecurrenceOccurrenceStatus.generated.name,
            'processed_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [occurrenceId],
        );
        return false;
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final recoverable = rule.type == TransactionType.send
          ? rule.isRecoverable
          : true;
      final repayable =
          rule.type == TransactionType.receive && rule.isRepayable;
      final txId = await txn.insert('transactions', {
        'entity_id': rule.entityId,
        'transaction_type': rule.type.name,
        'amount_paise': rule.amountPaise,
        'payment_mode': rule.paymentModeKey,
        'transaction_date': AppDate.isoDate(AppDate.dateOnly(scheduledDate)),
        'transaction_time': '09:00',
        'description': _nullIfEmpty(rule.description),
        'location': _nullIfEmpty(rule.location),
        'is_recoverable': recoverable ? 1 : 0,
        'is_repayable': repayable ? 1 : 0,
        'due_date': null,
        'expected_return_date': null,
        'category_id': rule.categoryId,
        'created_at': now,
        'updated_at': now,
      });
      for (final tagId in rule.tagIds.toSet()) {
        await txn.insert('transaction_tags', {
          'transaction_id': txId,
          'tag_id': tagId,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      final updated = await txn.update(
        'recurring_occurrences',
        {
          'status': RecurrenceOccurrenceStatus.generated.name,
          'generated_transaction_id': txId,
          'processed_at': now,
        },
        where: 'id = ? AND status = ?',
        whereArgs: [occurrenceId, RecurrenceOccurrenceStatus.pending.name],
      );
      if (updated != 1) {
        throw StateError('Recurring occurrence was already processed.');
      }
      await txn.update(
        'recurring_rules',
        {
          'last_generated_date': AppDate.isoDate(
            AppDate.dateOnly(scheduledDate),
          ),
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [rule.id],
      );
      await _activity.log(
        action: 'recurring.generated',
        entityId: rule.entityId,
        transactionId: txId,
        description:
            'Generated recurring ${rule.type.label.toLowerCase()} for ${AppDate.displayDate(scheduledDate)}',
        executor: txn,
      );
      return true;
    });
  }

  Future<void> skipOccurrence(int occurrenceId) async {
    final db = await _database.database;
    await db.update(
      'recurring_occurrences',
      {
        'status': RecurrenceOccurrenceStatus.skipped.name,
        'processed_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND status = ?',
      whereArgs: [occurrenceId, RecurrenceOccurrenceStatus.pending.name],
    );
  }

  static DateTime nextDate(
    DateTime from,
    RecurrenceFrequency frequency,
    int interval,
  ) {
    final d = AppDate.dateOnly(from);
    final step = interval <= 0 ? 1 : interval;
    return switch (frequency) {
      RecurrenceFrequency.daily => d.add(Duration(days: step)),
      RecurrenceFrequency.weekly => d.add(Duration(days: 7 * step)),
      RecurrenceFrequency.monthly => _addMonths(d, step),
      RecurrenceFrequency.yearly => _addMonths(d, 12 * step),
      RecurrenceFrequency.custom => d.add(Duration(days: step)),
    };
  }

  static DateTime _addMonths(DateTime date, int months) {
    final total = (date.year * 12 + (date.month - 1)) + months;
    final year = total ~/ 12;
    final month = (total % 12) + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = date.day > lastDay ? lastDay : date.day;
    return DateTime(year, month, day);
  }

  Future<List<int>> _tagIds(DatabaseExecutor db, int ruleId) async {
    final rows = await db.query(
      'recurring_rule_tags',
      columns: ['tag_id'],
      where: 'rule_id = ?',
      whereArgs: [ruleId],
    );
    return rows.map((r) => (r['tag_id'] as num).toInt()).toList();
  }

  Future<List<String>> _tagNames(DatabaseExecutor db, int ruleId) async {
    final rows = await db.rawQuery(
      'SELECT t.name FROM recurring_rule_tags rt JOIN tags t ON t.id = rt.tag_id WHERE rt.rule_id = ? ORDER BY t.name COLLATE NOCASE ASC',
      [ruleId],
    );
    return rows
        .map((r) => (r['name'] as String?) ?? '')
        .where((n) => n.isNotEmpty)
        .toList();
  }

  Future<void> _replaceTags(
    DatabaseExecutor txn,
    int ruleId,
    List<int> tagIds,
  ) async {
    await txn.delete(
      'recurring_rule_tags',
      where: 'rule_id = ?',
      whereArgs: [ruleId],
    );
    for (final tagId in tagIds.toSet()) {
      await txn.insert('recurring_rule_tags', {
        'rule_id': ruleId,
        'tag_id': tagId,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  static String? _nullIfEmpty(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }
}
