import '../../core/utils/app_date.dart';
import 'enums.dart';
import 'ledger_transaction.dart';

/// A reusable set of transaction inputs. It deliberately has no balance,
/// attachment, settlement or transaction-id fields: using a template always
/// creates a brand-new independent entry.
class TransactionTemplate {
  const TransactionTemplate({
    this.id,
    required this.name,
    required this.entityId,
    required this.entityName,
    required this.entityType,
    required this.type,
    required this.amountPaise,
    required this.paymentModeKey,
    this.transactionTime = '09:00',
    this.description,
    this.location,
    this.isRecoverable = true,
    this.isRepayable = false,
    this.dueDate,
    this.expectedReturnDate,
    this.categoryId,
    this.categoryName,
    this.tagIds = const [],
    this.tagNames = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String name;
  final int entityId;
  final String entityName;
  final EntityType entityType;
  final TransactionType type;
  final int amountPaise;

  /// Raw stored key: built-in enum name or custom payment mode name.
  final String paymentModeKey;
  final String transactionTime;
  final String? description;
  final String? location;

  /// Only meaningful for a send. Receives are always counted.
  final bool isRecoverable;

  /// Only meaningful for a receive: borrowed money that must be repaid.
  final bool isRepayable;
  final DateTime? dueDate;
  final DateTime? expectedReturnDate;
  final int? categoryId;
  final String? categoryName;
  final List<int> tagIds;
  final List<String> tagNames;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get paymentModeLabel => paymentModeLabelFromKey(paymentModeKey);

  String get categoryLabel =>
      categoryName?.trim().isNotEmpty == true ? categoryName!.trim() : 'None';

  String get tagsLabel => tagNames.isEmpty ? 'No tags' : tagNames.join(', ');

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'entity_id': entityId,
    'transaction_type': type.name,
    'amount_paise': amountPaise,
    'payment_mode': paymentModeKey,
    'transaction_time': transactionTime,
    'description': description,
    'location': location,
    'is_recoverable': type == TransactionType.send && isRecoverable ? 1 : 0,
    'is_repayable': type == TransactionType.receive && isRepayable ? 1 : 0,
    'due_date': dueDate == null ? null : AppDate.isoDate(dueDate!),
    'expected_return_date': expectedReturnDate == null
        ? null
        : AppDate.isoDate(expectedReturnDate!),
    'category_id': categoryId,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory TransactionTemplate.fromJoinedMap(
    Map<String, Object?> map, {
    List<int> tagIds = const [],
    List<String> tagNames = const [],
  }) {
    return TransactionTemplate(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] as String?) ?? 'Untitled template',
      entityId: (map['entity_id'] as num).toInt(),
      entityName: (map['entity_name'] as String?) ?? 'Unnamed',
      entityType: entityTypeFromDb(map['entity_type']),
      type: transactionTypeFromDb(map['transaction_type']),
      amountPaise: (map['amount_paise'] as num).toInt(),
      paymentModeKey:
          (map['payment_mode'] as String?) ?? PaymentMode.other.name,
      transactionTime: (map['transaction_time'] as String?) ?? '09:00',
      description: map['description'] as String?,
      location: map['location'] as String?,
      isRecoverable: ((map['is_recoverable'] as num?)?.toInt() ?? 1) == 1,
      isRepayable: ((map['is_repayable'] as num?)?.toInt() ?? 0) == 1,
      dueDate: AppDate.parseIsoDate(map['due_date']),
      expectedReturnDate: AppDate.parseIsoDate(map['expected_return_date']),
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
    );
  }
}

/// Editable prefill used by the transaction form. It never carries an old
/// transaction id, file attachment or settlement allocation.
class TransactionDraft {
  const TransactionDraft({
    this.entityId,
    required this.type,
    required this.amountPaise,
    required this.paymentModeKey,
    required this.date,
    required this.time,
    this.description,
    this.location,
    this.isRecoverable = true,
    this.isRepayable = false,
    this.currencyCode = 'INR',
    this.originalAmountMinor,
    this.currencyRateMicro,
    this.dueDate,
    this.expectedReturnDate,
    this.categoryId,
    this.categoryName,
    this.tagIds = const [],
    this.tagNames = const [],
  });

  final int? entityId;
  final TransactionType type;
  final int amountPaise;
  final String paymentModeKey;
  final DateTime date;
  final String time;
  final String? description;
  final String? location;
  final bool isRecoverable;
  final bool isRepayable;
  final String currencyCode;
  final int? originalAmountMinor;
  final int? currencyRateMicro;
  final DateTime? dueDate;
  final DateTime? expectedReturnDate;
  final int? categoryId;
  final String? categoryName;
  final List<int> tagIds;
  final List<String> tagNames;

  factory TransactionDraft.fromTemplate(TransactionTemplate template) {
    return TransactionDraft(
      entityId: template.entityId,
      type: template.type,
      amountPaise: template.amountPaise,
      paymentModeKey: template.paymentModeKey,
      date: AppDate.today(),
      time: template.transactionTime,
      description: template.description,
      location: template.location,
      isRecoverable: template.type == TransactionType.send
          ? template.isRecoverable
          : true,
      isRepayable: template.type == TransactionType.receive
          ? template.isRepayable
          : false,
      dueDate: template.dueDate,
      expectedReturnDate: template.expectedReturnDate,
      categoryId: template.categoryId,
      categoryName: template.categoryName,
      tagIds: template.tagIds,
      tagNames: template.tagNames,
    );
  }

  factory TransactionDraft.fromTransaction(LedgerTransaction transaction) {
    return TransactionDraft(
      entityId: transaction.entityId,
      type: transaction.type,
      amountPaise: transaction.amountPaise,
      paymentModeKey: transaction.paymentModeStorageKey,
      date: AppDate.today(),
      time: AppDate.isoTime(DateTime.now()),
      description: transaction.description,
      location: transaction.location,
      isRecoverable: transaction.type == TransactionType.send
          ? transaction.isRecoverable
          : true,
      isRepayable: transaction.type == TransactionType.receive
          ? transaction.isRepayable
          : false,
      currencyCode: transaction.currencyCode,
      originalAmountMinor: transaction.originalAmountMinor,
      currencyRateMicro: transaction.currencyRateMicro,
      dueDate: transaction.dueDate,
      expectedReturnDate: transaction.expectedReturnDate,
      categoryId: transaction.categoryId,
      categoryName: transaction.categoryName,
      tagIds: transaction.tags
          .where((tag) => tag.id != null)
          .map((tag) => tag.id!)
          .toList(),
      tagNames: transaction.tags.map((tag) => tag.displayName).toList(),
    );
  }
}
