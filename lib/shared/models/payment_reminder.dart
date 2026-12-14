import '../../core/utils/app_date.dart';
import 'enums.dart';

/// An optional payment reminder. Reminders never affect ledger balances.
class PaymentReminder {
  const PaymentReminder({
    this.id,
    required this.entityId,
    required this.amountPaise,
    required this.dueDate,
    this.notes,
    this.status = ReminderStatus.pending,
    this.notificationId,
    required this.createdAt,
  });

  final int? id;
  final int entityId;
  final int amountPaise;
  final DateTime dueDate;
  final String? notes;
  final ReminderStatus status;
  final int? notificationId;
  final DateTime createdAt;

  bool get isPending => status == ReminderStatus.pending;

  bool get isOverdue =>
      isPending && AppDate.dateOnly(dueDate).isBefore(AppDate.today());

  int get daysUntilDue => AppDate.daysBetween(AppDate.today(), dueDate);

  PaymentReminder copyWith({
    int? id,
    int? entityId,
    int? amountPaise,
    DateTime? dueDate,
    String? notes,
    ReminderStatus? status,
    int? notificationId,
    DateTime? createdAt,
    bool clearNotifications = false,
  }) {
    return PaymentReminder(
      id: id ?? this.id,
      entityId: entityId ?? this.entityId,
      amountPaise: amountPaise ?? this.amountPaise,
      dueDate: dueDate ?? this.dueDate,
      notes: notes ?? this.notes,
      status: status ?? this.status,
      notificationId: clearNotifications
          ? null
          : (notificationId ?? this.notificationId),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'entity_id': entityId,
    'amount_paise': amountPaise,
    'due_date': AppDate.isoDate(dueDate),
    'notes': notes,
    'status': status.name,
    'notification_id': notificationId,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory PaymentReminder.fromMap(Map<String, Object?> map) {
    return PaymentReminder(
      id: map['id'] as int?,
      entityId: (map['entity_id'] as num).toInt(),
      amountPaise: (map['amount_paise'] as num?)?.toInt() ?? 0,
      dueDate: AppDate.parseIsoDate(map['due_date']) ?? AppDate.today(),
      notes: map['notes'] as String?,
      status: reminderStatusFromDb(map['status']),
      notificationId: (map['notification_id'] as num?)?.toInt(),
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}

/// A reminder joined with its entity name/type for list display.
class ReminderWithEntity {
  const ReminderWithEntity({
    required this.reminder,
    required this.entityName,
    required this.entityType,
  });

  final PaymentReminder reminder;
  final String entityName;
  final EntityType entityType;

  factory ReminderWithEntity.fromJoinedMap(Map<String, Object?> map) {
    return ReminderWithEntity(
      reminder: PaymentReminder.fromMap(map),
      entityName: (map['entity_name'] as String?) ?? 'Unnamed',
      entityType: entityTypeFromDb(map['entity_type']),
    );
  }
}
