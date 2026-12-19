import '../../core/services/finance_service.dart';
import '../../core/utils/app_date.dart';
import 'enums.dart';
import 'overdue.dart';

/// A person or business in the ledger.
class LedgerEntity {
  const LedgerEntity({
    this.id,
    required this.type,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.notes,
    this.openingBalancePaise = 0,
    this.openingBalanceType = OpeningBalanceType.none,
    this.creditLimitPaise,
    this.syncId,
    this.createdBy,
    this.groupId,
    this.groupName,
    this.phones = const [],
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final EntityType type;
  final String name;
  final String? phone;
  final String? email;
  final String? address;
  final String? notes;

  /// Absolute opening balance amount, in paise.
  final int openingBalancePaise;
  final OpeningBalanceType openingBalanceType;

  /// Optional recoverable-outstanding ceiling. NULL means no configured limit.
  /// Non-recoverable expenses never consume this limit.
  final int? creditLimitPaise;

  /// Stable cross-device identity for shared-book sync (null until assigned
  /// by the repository on create, or backfilled by the v14 migration).
  final String? syncId;

  /// Display name of the virtual-book member who added this entity on their
  /// phone. Null in personal books and for older rows. Synced with the
  /// entity so every phone sharing the book sees who added it.
  final String? createdBy;

  bool get hasCreator => createdBy?.trim().isNotEmpty == true;

  /// Optional group (Family, Friends, Customers, Suppliers, or custom).
  final int? groupId;
  final String? groupName;

  /// Additional phone numbers beyond the primary [phone] column, in order.
  final List<String> phones;

  /// Every reachable number: stored extras first-class, primary included.
  List<String> get allPhones {
    final seen = <String>{};
    final result = <String>[];
    for (final value in [...phones, ?phone]) {
      final clean = value.trim();
      if (clean.isNotEmpty && seen.add(clean)) result.add(clean);
    }
    return result;
  }

  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Signed opening balance: positive means the user has to get money.
  int get signedOpeningBalancePaise => switch (openingBalanceType) {
    OpeningBalanceType.none => 0,
    OpeningBalanceType.get => openingBalancePaise,
    OpeningBalanceType.give => -openingBalancePaise,
  };

  bool get hasOpeningBalance =>
      openingBalanceType != OpeningBalanceType.none && openingBalancePaise > 0;

  LedgerEntity copyWith({
    int? id,
    EntityType? type,
    String? name,
    String? phone,
    String? email,
    String? address,
    String? notes,
    int? openingBalancePaise,
    OpeningBalanceType? openingBalanceType,
    int? creditLimitPaise,
    String? syncId,
    String? createdBy,
    int? groupId,
    String? groupName,
    List<String>? phones,
    bool? isArchived,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearPhone = false,
    bool clearEmail = false,
    bool clearAddress = false,
    bool clearNotes = false,
    bool clearCreditLimit = false,
  }) {
    return LedgerEntity(
      id: id ?? this.id,
      type: type ?? this.type,
      name: name ?? this.name,
      phone: clearPhone ? null : (phone ?? this.phone),
      email: clearEmail ? null : (email ?? this.email),
      address: clearAddress ? null : (address ?? this.address),
      notes: clearNotes ? null : (notes ?? this.notes),
      openingBalancePaise: openingBalancePaise ?? this.openingBalancePaise,
      openingBalanceType: openingBalanceType ?? this.openingBalanceType,
      creditLimitPaise: clearCreditLimit
          ? null
          : (creditLimitPaise ?? this.creditLimitPaise),
      syncId: syncId ?? this.syncId,
      createdBy: createdBy ?? this.createdBy,
      groupId: groupId ?? this.groupId,
      groupName: groupName ?? this.groupName,
      phones: phones ?? this.phones,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'type': type.name,
      'name': name.trim(),
      'phone': _emptyToNull(phone),
      'email': _emptyToNull(email),
      'address': _emptyToNull(address),
      'notes': _emptyToNull(notes),
      'opening_balance_paise': openingBalancePaise,
      'opening_balance_type': openingBalanceType.name,
      'credit_limit_paise': creditLimitPaise,
      'sync_id': syncId,
      'created_by': _emptyToNull(createdBy),
      'group_id': groupId,
      'is_archived': isArchived ? 1 : 0,
      'created_at': createdAt.toUtc().toIso8601String(),
      'updated_at': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory LedgerEntity.fromMap(Map<String, Object?> map) {
    final storedLimit = (map['credit_limit_paise'] as num?)?.toInt();
    return LedgerEntity(
      id: map['id'] as int?,
      type: entityTypeFromDb(map['type']),
      name: (map['name'] as String?) ?? '',
      phone: map['phone'] as String?,
      email: map['email'] as String?,
      address: map['address'] as String?,
      notes: map['notes'] as String?,
      openingBalancePaise: (map['opening_balance_paise'] as num?)?.toInt() ?? 0,
      openingBalanceType: openingBalanceTypeFromDb(map['opening_balance_type']),
      creditLimitPaise: (storedLimit == null || storedLimit <= 0)
          ? null
          : storedLimit,
      syncId: (map['sync_id'] as String?)?.trim().isNotEmpty == true
          ? (map['sync_id'] as String).trim()
          : null,
      createdBy: (map['created_by'] as String?)?.trim().isNotEmpty == true
          ? (map['created_by'] as String).trim()
          : null,
      groupId: (map['group_id'] as num?)?.toInt(),
      groupName: (map['group_name'] as String?)?.trim().isNotEmpty == true
          ? (map['group_name'] as String).trim()
          : null,
      isArchived: ((map['is_archived'] as num?)?.toInt() ?? 0) == 1,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }

  static String? _emptyToNull(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// The name as shown on statements.
  String get displayName => name.trim().isEmpty ? 'Unnamed' : name.trim();

  String get initials {
    final parts = displayName.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  String get createdDateLabel => AppDate.displayDate(createdAt);
}

/// An entity together with its derived, always-recalculated financials.
class EntityLedger {
  const EntityLedger({
    required this.entity,
    required this.totalSentPaise,
    required this.recoverableSentPaise,
    required this.totalReceivedPaise,
    required this.transactionCount,
    this.allocatedRepaymentPaise = 0,
    this.repayableReceivedPaise = 0,
    this.allocatedPayableRepaymentPaise = 0,
    this.lastTransactionDate,
  });

  final LedgerEntity entity;

  /// All money sent (including non-recoverable gifts/expenses).
  final int totalSentPaise;

  /// Only sent money the user expects back. Used for balance calculations.
  final int recoverableSentPaise;
  final int totalReceivedPaise;
  final int transactionCount;

  /// Receives explicitly linked to a recoverable send. A receive is never
  /// silently treated as a repayment.
  final int allocatedRepaymentPaise;

  /// Receives explicitly marked as borrowed money that must be repaid.
  final int repayableReceivedPaise;

  /// Sends explicitly linked as repayments of borrowed money.
  final int allocatedPayableRepaymentPaise;
  final DateTime? lastTransactionDate;

  int get nonRecoverableSentPaise =>
      FinanceService.instance.nonRecoverableExpensePaise(
        totalSentPaise: totalSentPaise,
        recoverableSentPaise: recoverableSentPaise,
      );

  /// Positive = user has to get. Negative = user has to give.
  ///
  /// Formula: opening (signed) + recoverable sends - all receives + linked
  /// payable repayments. Non-recoverable sent amounts (gifts/expenses) are
  /// intentionally excluded unless explicitly linked as a repayment.
  int get outstandingPaise => FinanceService.instance.netBalancePaise(
    signedOpeningBalancePaise: entity.signedOpeningBalancePaise,
    recoverableSentPaise: recoverableSentPaise,
    totalReceivedPaise: totalReceivedPaise,
    allocatedPayableRepaymentPaise: allocatedPayableRepaymentPaise,
  );

  /// Alias used by settlement/report screens: this is the entity's net money
  /// position, not the amount still tied to a specific recoverable send.
  int get netBalancePaise => outstandingPaise;

  /// Money still expected back on recoverable sends. Only repayments the user
  /// explicitly linked reduce this figure.
  int get recoverableOutstandingPaise =>
      FinanceService.instance.recoverableOutstandingPaise(
        signedOpeningBalancePaise: entity.signedOpeningBalancePaise,
        recoverableSentPaise: recoverableSentPaise,
        allocatedRepaymentPaise: allocatedRepaymentPaise,
      );

  /// Credit-limit check for the recoverable portion only. Gifts/expenses and
  /// net balance never affect this status.
  CreditLimitStatus get creditLimitStatus =>
      FinanceService.instance.creditLimitStatus(
        outstandingPaise: recoverableOutstandingPaise,
        creditLimitPaise: entity.creditLimitPaise,
      );

  /// Receivable principal still owed back, excluding opening balance.
  int get recoverablePrincipalOutstandingPaise =>
      FinanceService.instance.recoverablePrincipalOutstandingPaise(
        recoverableSentPaise: recoverableSentPaise,
        allocatedRepaymentPaise: allocatedRepaymentPaise,
      );

  /// Borrowed principal still to repay. Non-repayable receives never count.
  int get payableOutstandingPaise =>
      FinanceService.instance.payableOutstandingPaise(
        repayableReceivedPaise: repayableReceivedPaise,
        allocatedPayableRepaymentPaise: allocatedPayableRepaymentPaise,
      );

  int get nonRepayableReceivedPaise =>
      FinanceService.instance.nonRepayableReceivedPaise(
        totalReceivedPaise: totalReceivedPaise,
        repayableReceivedPaise: repayableReceivedPaise,
      );

  /// Non-recoverable sent money still available to repay borrowed money.
  int get unallocatedRepaymentSentPaise =>
      FinanceService.instance.unallocatedRepaymentSentPaise(
        totalSentPaise: totalSentPaise,
        recoverableSentPaise: recoverableSentPaise,
        allocatedPayableRepaymentPaise: allocatedPayableRepaymentPaise,
      );

  /// Signed explicit obligation position (opening included). Positive means
  /// still to get back; negative means still to repay.
  int get netObligationPaise => FinanceService.instance.netObligationPaise(
    signedOpeningBalancePaise: entity.signedOpeningBalancePaise,
    recoverableSentPaise: recoverableSentPaise,
    allocatedRepaymentPaise: allocatedRepaymentPaise,
    repayableReceivedPaise: repayableReceivedPaise,
    allocatedPayableRepaymentPaise: allocatedPayableRepaymentPaise,
  );

  /// Ordinary received money that has not been linked to a recoverable send.
  /// Borrowed (repayable) receives are tracked as payables, not left here.
  int get unallocatedReceivedPaise =>
      FinanceService.instance.unallocatedReceivedPaise(
        totalReceivedPaise: totalReceivedPaise,
        allocatedRepaymentPaise: allocatedRepaymentPaise,
        repayableReceivedPaise: repayableReceivedPaise,
      );

  int get outstandingToGetPaise => outstandingPaise > 0 ? outstandingPaise : 0;

  int get outstandingToGivePaise =>
      outstandingPaise < 0 ? -outstandingPaise : 0;

  BalanceStatus get status =>
      FinanceService.instance.statusFrom(outstandingPaise);

  bool get isSettled => outstandingPaise == 0;

  int get totalVolumePaise => totalSentPaise + totalReceivedPaise;
}

/// A named grouping for entities (Family, Friends, Customers, Suppliers…).
class EntityGroup {
  const EntityGroup({
    required this.id,
    required this.name,
    this.colorValue,
    required this.createdAt,
  });

  final int id;
  final String name;
  final int? colorValue;
  final DateTime createdAt;

  String get displayName => name.trim().isEmpty ? 'Unnamed group' : name.trim();

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'color_value': colorValue,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory EntityGroup.fromMap(Map<String, Object?> map) {
    return EntityGroup(
      id: (map['id'] as num?)?.toInt() ?? 0,
      name: (map['name'] as String?) ?? '',
      colorValue: (map['color_value'] as num?)?.toInt(),
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}
