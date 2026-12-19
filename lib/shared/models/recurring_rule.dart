import '../../core/utils/app_date.dart';
import 'enums.dart';

class RecurringRule {
  const RecurringRule({
    this.id,
    required this.entityId,
    required this.entityName,
    required this.entityType,
    required this.type,
    required this.amountPaise,
    required this.paymentModeKey,
    required this.frequency,
    this.interval = 1,
    required this.startDate,
    this.endDate,
    required this.nextDueDate,
    this.status = RecurrenceStatus.active,
    this.autoCreate = false,
    this.description,
    this.location,
    this.isRecoverable = true,
    this.isRepayable = false,
    this.categoryId,
    this.categoryName,
    this.tagIds = const [],
    this.tagNames = const [],
    required this.createdAt,
    required this.updatedAt,
    this.lastGeneratedDate,
  });

  final int? id;
  final int entityId;
  final String entityName;
  final EntityType entityType;
  final TransactionType type;
  final int amountPaise;
  final String paymentModeKey;
  final RecurrenceFrequency frequency;
  final int interval;
  final DateTime startDate;
  final DateTime? endDate;
  final DateTime nextDueDate;
  final RecurrenceStatus status;
  final bool autoCreate;
  final String? description;
  final String? location;
  final bool isRecoverable;
  final bool isRepayable;
  final int? categoryId;
  final String? categoryName;
  final List<int> tagIds;
  final List<String> tagNames;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastGeneratedDate;

  bool get isActive => status == RecurrenceStatus.active;

  String get frequencyLabel => switch (frequency) {
    RecurrenceFrequency.daily =>
      interval <= 1 ? 'Daily' : 'Every $interval days',
    RecurrenceFrequency.weekly =>
      interval <= 1 ? 'Weekly' : 'Every $interval weeks',
    RecurrenceFrequency.monthly =>
      interval <= 1 ? 'Monthly' : 'Every $interval months',
    RecurrenceFrequency.yearly =>
      interval <= 1 ? 'Yearly' : 'Every $interval years',
    RecurrenceFrequency.custom => 'Every $interval days',
  };

  Map<String, Object?> toMap() => {
    'id': id,
    'entity_id': entityId,
    'transaction_type': type.name,
    'amount_paise': amountPaise,
    'payment_mode': paymentModeKey,
    'frequency': frequency.name,
    'interval_count': interval,
    'start_date': AppDate.isoDate(startDate),
    'end_date': endDate == null ? null : AppDate.isoDate(endDate!),
    'next_due_date': AppDate.isoDate(nextDueDate),
    'status': status.name,
    'auto_create': autoCreate ? 1 : 0,
    'description': description,
    'location': location,
    'is_recoverable': isRecoverable ? 1 : 0,
    'is_repayable': isRepayable ? 1 : 0,
    'category_id': categoryId,
    'last_generated_date': lastGeneratedDate == null
        ? null
        : AppDate.isoDate(lastGeneratedDate!),
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory RecurringRule.fromJoinedMap(
    Map<String, Object?> map, {
    List<int> tagIds = const [],
    List<String> tagNames = const [],
  }) {
    return RecurringRule(
      id: (map['id'] as num?)?.toInt(),
      entityId: (map['entity_id'] as num).toInt(),
      entityName: (map['entity_name'] as String?) ?? 'Unnamed',
      entityType: entityTypeFromDb(map['entity_type']),
      type: transactionTypeFromDb(map['transaction_type']),
      amountPaise: (map['amount_paise'] as num).toInt(),
      paymentModeKey:
          (map['payment_mode'] as String?) ?? PaymentMode.other.name,
      frequency: recurrenceFrequencyFromDb(map['frequency']),
      interval: (map['interval_count'] as num?)?.toInt() ?? 1,
      startDate: AppDate.parseIsoDate(map['start_date']) ?? DateTime.now(),
      endDate: AppDate.parseIsoDate(map['end_date']),
      nextDueDate: AppDate.parseIsoDate(map['next_due_date']) ?? DateTime.now(),
      status: recurrenceStatusFromDb(map['status']),
      autoCreate: ((map['auto_create'] as num?)?.toInt() ?? 0) == 1,
      description: map['description'] as String?,
      location: map['location'] as String?,
      isRecoverable: ((map['is_recoverable'] as num?)?.toInt() ?? 1) == 1,
      isRepayable: ((map['is_repayable'] as num?)?.toInt() ?? 0) == 1,
      categoryId: (map['category_id'] as num?)?.toInt(),
      categoryName: map['category_name'] as String?,
      tagIds: tagIds,
      tagNames: tagNames,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      lastGeneratedDate: AppDate.parseIsoDate(map['last_generated_date']),
    );
  }
}

class RecurringOccurrence {
  const RecurringOccurrence({
    this.id,
    required this.ruleId,
    required this.scheduledDate,
    required this.status,
    this.generatedTransactionId,
    required this.createdAt,
    this.processedAt,
  });

  final int? id;
  final int ruleId;
  final DateTime scheduledDate;
  final RecurrenceOccurrenceStatus status;
  final int? generatedTransactionId;
  final DateTime createdAt;
  final DateTime? processedAt;

  factory RecurringOccurrence.fromMap(Map<String, Object?> map) {
    return RecurringOccurrence(
      id: (map['id'] as num?)?.toInt(),
      ruleId: (map['rule_id'] as num).toInt(),
      scheduledDate:
          AppDate.parseIsoDate(map['scheduled_date']) ?? DateTime.now(),
      status: recurrenceOccurrenceStatusFromDb(map['status']),
      generatedTransactionId: (map['generated_transaction_id'] as num?)
          ?.toInt(),
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      processedAt: DateTime.tryParse(map['processed_at'] as String? ?? '')
          ?.toLocal(),
    );
  }
}
