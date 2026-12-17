import 'package:flutter/material.dart';

import '../../../core/utils/app_date.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/transaction_template.dart';

/// One-tap presets for the very small, everyday transactions that should
/// never need a new contact: tap a tile, type the amount, done. Every
/// preset records against the built-in General entity as a non-recoverable
/// send (a small buy/gift, so it never creates a fake "to get back" balance)
/// and the user can still change anything in the form before saving.
class QuickSpendPreset {
  const QuickSpendPreset({
    required this.label,
    required this.description,
    required this.icon,
  });

  /// Tile caption shown on the dashboard.
  final String label;

  /// Description prefilled into the transaction form.
  final String description;

  final IconData icon;

  /// Builds the form prefill for this preset. [lastAmountPaise] is the most
  /// recent amount used for the same description, when one exists, so
  /// repeats like daily lunch take two taps.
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

/// The built-in everyday spends. Keep labels short — tiles are compact.
const List<QuickSpendPreset> quickSpendPresets = [
  QuickSpendPreset(
    label: 'Lunch',
    description: 'Lunch',
    icon: Icons.restaurant_outlined,
  ),
  QuickSpendPreset(
    label: 'Tea',
    description: 'Tea / coffee',
    icon: Icons.local_cafe_outlined,
  ),
  QuickSpendPreset(
    label: 'Groceries',
    description: 'Groceries',
    icon: Icons.shopping_cart_outlined,
  ),
  QuickSpendPreset(
    label: 'Shoes',
    description: 'Shoes',
    icon: Icons.shopping_bag_outlined,
  ),
  QuickSpendPreset(
    label: 'Travel',
    description: 'Travel',
    icon: Icons.directions_bus_outlined,
  ),
  QuickSpendPreset(
    label: 'Bills',
    description: 'Bill / recharge',
    icon: Icons.receipt_long_outlined,
  ),
  QuickSpendPreset(
    label: 'Movie',
    description: 'Movie',
    icon: Icons.movie_outlined,
  ),
  QuickSpendPreset(
    label: 'Medicine',
    description: 'Medicine',
    icon: Icons.medical_services_outlined,
  ),
];
