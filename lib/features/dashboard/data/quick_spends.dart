import 'package:flutter/material.dart';

import '../../../core/utils/app_date.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/transaction_template.dart';

/// Selectable tile icons for user-created quick spends. The string key is
/// persisted; the IconData is derived at display time so the database never
/// stores a Flutter implementation detail.
class QuickSpendIconOption {
  const QuickSpendIconOption({
    required this.key,
    required this.label,
    required this.icon,
  });

  final String key;
  final String label;
  final IconData icon;
}

const List<QuickSpendIconOption> quickSpendIconOptions = [
  QuickSpendIconOption(
    key: 'restaurant',
    label: 'Food',
    icon: Icons.restaurant_outlined,
  ),
  QuickSpendIconOption(
    key: 'cafe',
    label: 'Tea / coffee',
    icon: Icons.local_cafe_outlined,
  ),
  QuickSpendIconOption(
    key: 'cart',
    label: 'Groceries',
    icon: Icons.shopping_cart_outlined,
  ),
  QuickSpendIconOption(
    key: 'bag',
    label: 'Shopping',
    icon: Icons.shopping_bag_outlined,
  ),
  QuickSpendIconOption(
    key: 'bus',
    label: 'Travel',
    icon: Icons.directions_bus_outlined,
  ),
  QuickSpendIconOption(
    key: 'receipt',
    label: 'Bills',
    icon: Icons.receipt_long_outlined,
  ),
  QuickSpendIconOption(
    key: 'movie',
    label: 'Entertainment',
    icon: Icons.movie_outlined,
  ),
  QuickSpendIconOption(
    key: 'medical',
    label: 'Medical',
    icon: Icons.medical_services_outlined,
  ),
  QuickSpendIconOption(
    key: 'payments',
    label: 'Other',
    icon: Icons.payments_outlined,
  ),
];

class QuickSpendIcons {
  QuickSpendIcons._();

  static const String fallbackKey = 'payments';

  static final Map<String, IconData> _icons = {
    for (final option in quickSpendIconOptions) option.key: option.icon,
  };

  static bool isValid(String key) => _icons.containsKey(key);

  static IconData iconFor(String key) => _icons[key] ?? Icons.payments_outlined;
}

/// Original built-in everyday spends. They are seeded into the database once,
/// then become ordinary editable/deletable quick-spend rows. A zero amount
/// means the user has not saved one yet.
class QuickSpendPreset {
  const QuickSpendPreset({
    required this.label,
    required this.description,
    required this.iconName,
  });

  final String label;
  final String description;
  final String iconName;

  IconData get icon => QuickSpendIcons.iconFor(iconName);

  /// Kept for callers that seed from the compile-time presets.
  TransactionDraft draftFor({
    required int generalEntityId,
    int? lastAmountPaise,
  }) {
    final now = DateTime.now();
    return TransactionDraft(
      entityId: generalEntityId,
      type: TransactionType.send,
      amountPaise: lastAmountPaise ?? 0,
      paymentModeKey: PaymentMode.cash.name,
      date: AppDate.today(),
      time: AppDate.isoTime(now),
      description: description,
      isRecoverable: false,
    );
  }
}

const List<QuickSpendPreset> quickSpendPresets = [
  QuickSpendPreset(
    label: 'Lunch',
    description: 'Lunch',
    iconName: 'restaurant',
  ),
  QuickSpendPreset(label: 'Tea', description: 'Tea / coffee', iconName: 'cafe'),
  QuickSpendPreset(
    label: 'Groceries',
    description: 'Groceries',
    iconName: 'cart',
  ),
  QuickSpendPreset(label: 'Shoes', description: 'Shoes', iconName: 'bag'),
  QuickSpendPreset(label: 'Travel', description: 'Travel', iconName: 'bus'),
  QuickSpendPreset(
    label: 'Bills',
    description: 'Bill / recharge',
    iconName: 'receipt',
  ),
  QuickSpendPreset(label: 'Movie', description: 'Movie', iconName: 'movie'),
  QuickSpendPreset(
    label: 'Medicine',
    description: 'Medicine',
    iconName: 'medical',
  ),
];

/// A persisted quick spend. Its amount is stored in integer paise, so tiles
/// and the management list can be filtered and sorted by amount without
/// reverse-engineering old transaction descriptions.
class QuickSpend {
  const QuickSpend({
    required this.id,
    this.syncId,
    required this.label,
    required this.description,
    required this.iconName,
    required this.amountPaise,
    required this.sortOrder,
    required this.createdAt,
    required this.updatedAt,
    this.isDeleted = false,
  });

  final int id;

  /// Stable cross-device identity for shared-book sync (null on rows created
  /// before quick spends synced; backfilled on first sync).
  final String? syncId;

  final String label;
  final String description;
  final String iconName;
  final int amountPaise;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isDeleted;

  IconData get icon => QuickSpendIcons.iconFor(iconName);

  factory QuickSpend.fromMap(Map<String, Object?> map) {
    return QuickSpend(
      id: (map['id'] as num).toInt(),
      syncId: (map['sync_id'] as String?)?.trim().isNotEmpty == true
          ? (map['sync_id'] as String).trim()
          : null,
      label: (map['label'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
      iconName: (map['icon_name'] as String?) ?? QuickSpendIcons.fallbackKey,
      amountPaise: (map['amount_paise'] as num?)?.toInt() ?? 0,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse((map['created_at'] as String?) ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt:
          DateTime.tryParse((map['updated_at'] as String?) ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      isDeleted: ((map['is_deleted'] as num?)?.toInt() ?? 0) == 1,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'sync_id': syncId,
    'label': label,
    'description': description,
    'icon_name': iconName,
    'amount_paise': amountPaise,
    'sort_order': sortOrder,
    'is_deleted': isDeleted ? 1 : 0,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  QuickSpend copyWith({
    String? syncId,
    String? label,
    String? description,
    String? iconName,
    int? amountPaise,
    int? sortOrder,
    bool? isDeleted,
    DateTime? updatedAt,
  }) {
    return QuickSpend(
      id: id,
      syncId: syncId ?? this.syncId,
      label: label ?? this.label,
      description: description ?? this.description,
      iconName: iconName ?? this.iconName,
      amountPaise: amountPaise ?? this.amountPaise,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  /// Prefills the transaction form with the stored amount and this row's
  /// description. Quick spends are always non-recoverable sends against the
  /// built-in General entity, so they never create a fake "to get back" balance.
  TransactionDraft draftFor({required int generalEntityId}) {
    final now = DateTime.now();
    return TransactionDraft(
      entityId: generalEntityId,
      type: TransactionType.send,
      amountPaise: amountPaise,
      paymentModeKey: PaymentMode.cash.name,
      date: AppDate.today(),
      time: AppDate.isoTime(now),
      description: description,
      isRecoverable: false,
    );
  }
}
