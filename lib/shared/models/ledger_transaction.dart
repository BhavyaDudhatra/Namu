import 'package:flutter/widgets.dart';

import '../../core/utils/app_date.dart';
import 'enums.dart';
import 'organization.dart';

/// A single send / receive record, joined with basic entity information for
/// display. Financial totals are always derived from these rows in the
/// database; no balance is ever stored on the entity.
class LedgerTransaction {
  const LedgerTransaction({
    required this.id,
    required this.entityId,
    required this.entityName,
    required this.entityType,
    required this.type,
    required this.amountPaise,
    required this.paymentMode,
    this.paymentModeKey,
    required this.date,
    required this.time,
    this.description,
    this.location,
    this.isRecoverable = true,
    this.isRepayable = false,
    this.dueDate,
    this.expectedReturnDate,
    this.categoryId,
    this.categoryName,
    this.categoryColorValue,
    this.currencyCode = 'INR',
    this.originalAmountMinor,
    this.currencyRateMicro,
    this.tags = const [],
    required this.createdAt,
    required this.updatedAt,
    this.syncId,
    this.createdBy,
    this.deletedAt,
    this.attachments = const [],
  });

  final int id;
  final int entityId;
  final String entityName;
  final EntityType entityType;
  final TransactionType type;
  final int amountPaise;

  /// Built-in mode for compatibility; custom modes use [PaymentMode.other] plus [paymentModeKey].
  final PaymentMode paymentMode;

  /// Raw stored key (built-in enum name or custom mode name).
  final String? paymentModeKey;
  final DateTime date;

  /// Stored as 24-hour `HH:mm`.
  final String time;
  final String? description;
  final String? location;

  /// For "send": whether this money is expected back. Gifts/expenses are false.
  /// For "receive" this is always true (does not apply).
  final bool isRecoverable;

  /// For "receive": whether this borrowed money must be repaid. For "send"
  /// this is always false (does not apply).
  final bool isRepayable;

  /// Optional due date for recoverable money you expect back, or for borrowed
  /// money you need to repay.
  final DateTime? dueDate;

  /// Optional expected return/promise date.
  final DateTime? expectedReturnDate;

  /// Optional organization labels. They never affect any balance.
  final int? categoryId;
  final String? categoryName;
  final int? categoryColorValue;

  /// ISO code of the currency the amount was entered in. `amountPaise` is
  /// always canonical INR paise; foreign entries also keep the original
  /// minor amount and the rate snapshot used for conversion.
  final String currencyCode;
  final int? originalAmountMinor;

  /// INR paise per foreign minor unit × 1e6 at entry time (null for INR).
  final int? currencyRateMicro;
  final List<TransactionTag> tags;

  bool get isForeignCurrency =>
      currencyCode.toUpperCase() != 'INR' && originalAmountMinor != null;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Stable cross-device Transaction ID for shared-book sync. The integer
  /// [id] is only a local key; this UUID is the identity other phones use.
  final String? syncId;

  /// Display name of the virtual-book member who created this entry on their
  /// phone. Null in personal books and for entries made before this was
  /// recorded. Synced with the transaction so every phone shows the author.
  final String? createdBy;

  bool get hasCreator => createdBy?.trim().isNotEmpty == true;

  /// Non-null when this transaction is in trash (soft-deleted).
  final DateTime? deletedAt;
  final List<TransactionAttachment> attachments;

  bool get isDeleted => deletedAt != null;

  bool get isSend => type == TransactionType.send;

  /// A send is a receivable principal only when repayment is expected.
  bool get isReceivablePrincipal => isSend && isRecoverable;

  /// A receive is a payable principal only when it was borrowed.
  bool get isPayablePrincipal => !isSend && isRepayable;

  /// Either side of an explicit lending/borrowing obligation.
  bool get isObligationPrincipal => isReceivablePrincipal || isPayablePrincipal;

  /// Short user-facing obligation label used in lists, exports and filters.
  String get obligationLabel {
    if (isSend) {
      return isRecoverable ? 'Recoverable' : 'Non-recoverable';
    }
    return isRepayable ? 'Repayable' : 'Non-repayable';
  }

  /// Longer explanation shown on transaction detail.
  String get obligationDescription {
    if (isSend) {
      return isRecoverable
          ? 'Expect repayment — counted as money to get back'
          : 'No repayment expected — gift/expense';
    }
    return isRepayable
        ? 'Need to repay — borrowed money still owed'
        : 'No repayment needed — ordinary money received';
  }

  /// Cash-flow sign: sending money leaves the wallet, receiving adds to it.
  int get cashflowPaise => isSend ? -amountPaise : amountPaise;

  /// Effect on the entity's outstanding balance (positive = to get).
  /// Non-recoverable sends do not affect the balance.
  int get balanceEffectPaise {
    if (!isSend) return -amountPaise;
    return isRecoverable ? amountPaise : 0;
  }

  String get timeLabel => AppDate.displayTime(time);

  String get dateLabel => AppDate.displayDate(date);

  String get reference => 'TXN-${id.toString().padLeft(6, '0')}';

  /// Short display form of the stable cross-device [syncId] (e.g. for the
  /// transaction detail row); the full ID is what gets copied/shared.
  String get syncShortId {
    final value = syncId?.trim() ?? '';
    if (value.isEmpty) return '—';
    return value.length > 13 ? '${value.substring(0, 13)}…' : value;
  }

  String get categoryLabel => categoryName?.trim().isNotEmpty == true
      ? categoryName!.trim()
      : 'Uncategorized';

  String get tagsLabel {
    if (tags.isEmpty) return 'No tags';
    return tags.map((tag) => tag.displayName).join(', ');
  }

  String get paymentModeStorageKey => paymentModeKey ?? paymentMode.name;
  String get paymentModeLabel => paymentModeLabelFromKey(paymentModeStorageKey);
  IconData get paymentModeIcon => paymentModeIconFromKey(paymentModeStorageKey);

  DateTime get occurredAt => DateTime(
    date.year,
    date.month,
    date.day,
    int.tryParse(time.split(':').first) ?? 0,
    int.tryParse(time.split(':').length > 1 ? time.split(':')[1] : '0') ?? 0,
  );

  LedgerTransaction copyWith({List<TransactionAttachment>? attachments}) {
    return LedgerTransaction(
      id: id,
      entityId: entityId,
      entityName: entityName,
      entityType: entityType,
      type: type,
      amountPaise: amountPaise,
      paymentMode: paymentMode,
      paymentModeKey: paymentModeKey,
      date: date,
      time: time,
      description: description,
      location: location,
      isRecoverable: isRecoverable,
      isRepayable: isRepayable,
      dueDate: dueDate,
      expectedReturnDate: expectedReturnDate,
      categoryId: categoryId,
      categoryName: categoryName,
      categoryColorValue: categoryColorValue,
      currencyCode: currencyCode,
      originalAmountMinor: originalAmountMinor,
      currencyRateMicro: currencyRateMicro,
      tags: tags,
      createdAt: createdAt,
      updatedAt: updatedAt,
      syncId: syncId,
      createdBy: createdBy,
      deletedAt: deletedAt,
      attachments: attachments ?? this.attachments,
    );
  }

  factory LedgerTransaction.fromJoinedMap(
    Map<String, Object?> map, {
    List<TransactionAttachment> attachments = const [],
    List<TransactionTag> tags = const [],
  }) {
    return LedgerTransaction(
      id: map['id'] as int,
      entityId: map['entity_id'] as int,
      entityName: (map['entity_name'] as String?) ?? 'Unnamed',
      entityType: entityTypeFromDb(map['entity_type']),
      type: transactionTypeFromDb(map['transaction_type']),
      amountPaise: (map['amount_paise'] as num).toInt(),
      paymentMode: paymentModeFromDb(map['payment_mode']),
      paymentModeKey:
          (map['payment_mode'] as String?) ?? PaymentMode.other.name,
      date: AppDate.parseIsoDate(map['transaction_date']) ?? DateTime.now(),
      time: (map['transaction_time'] as String?) ?? '00:00',
      description: map['description'] as String?,
      location: map['location'] as String?,
      isRecoverable: ((map['is_recoverable'] as num?)?.toInt() ?? 1) == 1,
      // Older rows/backups have no column value; never infer a loan.
      isRepayable: ((map['is_repayable'] as num?)?.toInt() ?? 0) == 1,
      dueDate: AppDate.parseIsoDate(map['due_date']),
      expectedReturnDate: AppDate.parseIsoDate(map['expected_return_date']),
      categoryId: (map['category_id'] as num?)?.toInt(),
      categoryName: map['category_name'] as String?,
      categoryColorValue: (map['category_color_value'] as num?)?.toInt(),
      currencyCode:
          ((map['currency_code'] as String?)?.trim().toUpperCase().isNotEmpty ==
              true)
          ? (map['currency_code'] as String).trim().toUpperCase()
          : 'INR',
      originalAmountMinor: (map['original_amount_minor'] as num?)?.toInt(),
      currencyRateMicro: (map['currency_rate_micro'] as num?)?.toInt(),
      tags: tags,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      deletedAt: DateTime.tryParse(map['deleted_at'] as String? ?? '')
          ?.toLocal(),
      syncId: (map['sync_id'] as String?)?.trim().isNotEmpty == true
          ? (map['sync_id'] as String).trim()
          : null,
      createdBy: (map['created_by'] as String?)?.trim().isNotEmpty == true
          ? (map['created_by'] as String).trim()
          : null,
      attachments: attachments,
    );
  }
}

/// A file attached to a transaction. Files live in app-private storage; only
/// the path is persisted in SQLite.
class TransactionAttachment {
  const TransactionAttachment({
    this.id,
    required this.transactionId,
    required this.filePath,
    required this.fileType,
    this.fileName,
    required this.createdAt,
  });

  final int? id;
  final int transactionId;
  final String filePath;

  /// `image` or `document`.
  final String fileType;
  final String? fileName;
  final DateTime createdAt;

  bool get isImage => fileType == 'image';

  String get displayName =>
      fileName ??
      (() {
        final parts = filePath.split(RegExp(r'[/\\]'));
        return parts.isEmpty ? null : parts.last;
      })() ??
      (isImage ? 'Image' : 'Document');

  Map<String, Object?> toMap() => {
    'id': id,
    'transaction_id': transactionId,
    'file_path': filePath,
    'file_type': fileType,
    'file_name': fileName,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory TransactionAttachment.fromMap(Map<String, Object?> map) {
    return TransactionAttachment(
      id: map['id'] as int?,
      transactionId: (map['transaction_id'] as num).toInt(),
      filePath: (map['file_path'] as String?) ?? '',
      fileType: (map['file_type'] as String?) ?? 'document',
      fileName: map['file_name'] as String?,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}
