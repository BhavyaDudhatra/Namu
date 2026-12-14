import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/payment_reminder.dart';

/// Reminders are independent of balances. They only schedule local
/// notifications and are never included in outstanding calculations.
class ReminderRepository {
  ReminderRepository(this._database, this._notifications);

  final AppDatabase _database;
  final NotificationService _notifications;

  Future<int> create({
    required int entityId,
    required String entityName,
    required int amountPaise,
    required DateTime dueDate,
    String? notes,
    String notificationTime = AppConstants.defaultReminderTime,
  }) async {
    final db = await _database.database;
    final createdAt = DateTime.now().toUtc().toIso8601String();
    final id = await db.insert('reminders', {
      'entity_id': entityId,
      'amount_paise': amountPaise,
      'due_date': AppDate.isoDate(dueDate),
      'notes': notes?.trim().isEmpty ?? true ? null : notes!.trim(),
      'status': ReminderStatus.pending.name,
      'notification_id': null,
      'created_at': createdAt,
    });
    await db.update(
      'reminders',
      {'notification_id': id},
      where: 'id = ?',
      whereArgs: [id],
    );
    await _schedule(
      id: id,
      entityName: entityName,
      amountPaise: amountPaise,
      dueDate: dueDate,
      notes: notes,
      notificationTime: notificationTime,
    );
    return id;
  }

  Future<void> updateReminder({
    required PaymentReminder reminder,
    required String entityName,
    String notificationTime = AppConstants.defaultReminderTime,
  }) async {
    final id = reminder.id;
    if (id == null) throw ArgumentError('Reminder id is required.');
    final db = await _database.database;
    final oldNotificationId = await _notificationIdOf(id);
    if (oldNotificationId != null) {
      await _notifications.cancel(oldNotificationId);
    }
    await db.update(
      'reminders',
      {
        'entity_id': reminder.entityId,
        'amount_paise': reminder.amountPaise,
        'due_date': AppDate.isoDate(reminder.dueDate),
        'notes': reminder.notes?.trim().isEmpty ?? true
            ? null
            : reminder.notes!.trim(),
        'status': reminder.status.name,
        'notification_id': id,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (reminder.status == ReminderStatus.pending) {
      await _schedule(
        id: id,
        entityName: entityName,
        amountPaise: reminder.amountPaise,
        dueDate: reminder.dueDate,
        notes: reminder.notes,
        notificationTime: notificationTime,
      );
    }
  }

  Future<void> setStatus(int id, ReminderStatus status) async {
    final db = await _database.database;
    await db.update(
      'reminders',
      {'status': status.name},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (status == ReminderStatus.completed) {
      await _notifications.cancel(id);
    }
  }

  Future<void> delete(int id) async {
    final db = await _database.database;
    await _notifications.cancel(id);
    await db.delete('reminders', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<ReminderWithEntity>> getAll({
    ReminderStatus? status,
    int? entityId,
    bool pendingOnly = false,
  }) async {
    final db = await _database.database;
    final where = <String>[];
    final args = <Object?>[];
    if (pendingOnly) {
      where.add('r.status = ?');
      args.add(ReminderStatus.pending.name);
    } else if (status != null) {
      where.add('r.status = ?');
      args.add(status.name);
    }
    if (entityId != null) {
      where.add('r.entity_id = ?');
      args.add(entityId);
    }
    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final rows = await db.rawQuery('''
      SELECT r.*, e.name AS entity_name, e.type AS entity_type
      FROM reminders r
      JOIN entities e ON e.id = r.entity_id
      $whereSql
      ORDER BY r.status ASC, r.due_date ASC, r.id DESC
    ''', args);
    return rows.map(ReminderWithEntity.fromJoinedMap).toList();
  }

  Future<int> pendingCount() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM reminders WHERE status = ?',
      [ReminderStatus.pending.name],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<List<Map<String, Object?>>> rawReminders() async {
    final db = await _database.database;
    return db.query('reminders', orderBy: 'id ASC');
  }

  /// Called at startup and after a restore to re-register notifications.
  Future<void> rescheduleAllPending({
    String notificationTime = AppConstants.defaultReminderTime,
  }) async {
    final pending = await getAll(pendingOnly: true);
    for (final item in pending) {
      final reminder = item.reminder;
      final id = reminder.id;
      if (id == null) continue;
      await _schedule(
        id: id,
        entityName: item.entityName,
        amountPaise: reminder.amountPaise,
        dueDate: reminder.dueDate,
        notes: reminder.notes,
        notificationTime: notificationTime,
      );
    }
  }

  Future<void> _schedule({
    required int id,
    required String entityName,
    required int amountPaise,
    required DateTime dueDate,
    String? notes,
    required String notificationTime,
  }) async {
    final parts = notificationTime.split(':');
    final hour = int.tryParse(parts.first) ?? 9;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    final at = DateTime(
      dueDate.year,
      dueDate.month,
      dueDate.day,
      hour,
      minute,
    );
    final amountLabel = amountPaise > 0 ? ' ${Money.format(amountPaise)}' : '';
    final note = (notes ?? '').trim();
    final body = note.isEmpty
        ? 'Payment reminder for $entityName$amountLabel.'
        : 'Payment reminder for $entityName$amountLabel. $note';
    await _notifications.schedule(
      id: id,
      title: 'NAMU payment reminder',
      body: body,
      dateTime: at,
      payload: 'reminder:$id',
    );
  }

  Future<int?> _notificationIdOf(int id) async {
    final db = await _database.database;
    final rows = await db.query(
      'reminders',
      columns: ['notification_id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (rows.first['notification_id'] as num?)?.toInt();
  }
}
