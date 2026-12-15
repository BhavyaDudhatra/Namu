import 'package:flutter/material.dart';

/// A person or a business with whom money is exchanged.
enum EntityType { person, business }

extension EntityTypeX on EntityType {
  String get label => switch (this) {
    EntityType.person => 'Person',
    EntityType.business => 'Business',
  };

  String get pluralLabel => switch (this) {
    EntityType.person => 'People',
    EntityType.business => 'Businesses',
  };

  IconData get icon => switch (this) {
    EntityType.person => Icons.person_rounded,
    EntityType.business => Icons.storefront_rounded,
  };
}

EntityType entityTypeFromDb(Object? value) {
  return EntityType.values.firstWhere(
    (type) => type.name == value,
    orElse: () => EntityType.person,
  );
}

/// Direction of a ledger entry from the app user's perspective.
enum TransactionType { send, receive }

extension TransactionTypeX on TransactionType {
  String get label => switch (this) {
    TransactionType.send => 'Send',
    TransactionType.receive => 'Receive',
  };

  String get sentenceLabel => switch (this) {
    TransactionType.send => 'Money sent',
    TransactionType.receive => 'Money received',
  };

  IconData get icon => switch (this) {
    TransactionType.send => Icons.arrow_upward_rounded,
    TransactionType.receive => Icons.arrow_downward_rounded,
  };

  bool get isSend => this == TransactionType.send;
}

TransactionType transactionTypeFromDb(Object? value) {
  return TransactionType.values.firstWhere(
    (type) => type.name == value,
    orElse: () => TransactionType.send,
  );
}

/// Supported payment instruments.
enum PaymentMode {
  cash,
  upi,
  bankTransfer,
  debitCard,
  creditCard,
  cheque,
  other,
}

extension PaymentModeX on PaymentMode {
  String get key => name;

  String get label => switch (this) {
    PaymentMode.cash => 'Cash',
    PaymentMode.upi => 'UPI',
    PaymentMode.bankTransfer => 'Bank Transfer',
    PaymentMode.debitCard => 'Debit Card',
    PaymentMode.creditCard => 'Credit Card',
    PaymentMode.cheque => 'Cheque',
    PaymentMode.other => 'Other',
  };

  IconData get icon => switch (this) {
    PaymentMode.cash => Icons.payments_rounded,
    PaymentMode.upi => Icons.qr_code_rounded,
    PaymentMode.bankTransfer => Icons.account_balance_rounded,
    PaymentMode.debitCard => Icons.credit_card_rounded,
    PaymentMode.creditCard => Icons.credit_card_rounded,
    PaymentMode.cheque => Icons.receipt_long_rounded,
    PaymentMode.other => Icons.more_horiz_rounded,
  };
}

PaymentMode? builtInPaymentModeFromDb(Object? value) {
  for (final mode in PaymentMode.values) {
    if (mode.name == value) return mode;
  }
  return null;
}

PaymentMode paymentModeFromDb(Object? value) {
  return builtInPaymentModeFromDb(value) ?? PaymentMode.other;
}

/// Resolves a stored payment mode key (built-in enum name or custom name).
String paymentModeLabelFromKey(String key) {
  final builtIn = builtInPaymentModeFromDb(key);
  if (builtIn != null) return builtIn.label;
  final trimmed = key.trim();
  return trimmed.isEmpty ? 'Other' : trimmed;
}

IconData paymentModeIconFromKey(String key) {
  final builtIn = builtInPaymentModeFromDb(key);
  return builtIn?.icon ?? Icons.payments_outlined;
}

String normalizePaymentModeKey(String value) => value.trim();

/// How the entity's balance looked before any transaction was recorded.
enum OpeningBalanceType { none, get, give }

extension OpeningBalanceTypeX on OpeningBalanceType {
  String get label => switch (this) {
    OpeningBalanceType.none => 'No opening balance',
    OpeningBalanceType.get => 'You have to get',
    OpeningBalanceType.give => 'You have to give',
  };

  String get shortLabel => switch (this) {
    OpeningBalanceType.none => 'None',
    OpeningBalanceType.get => 'To get',
    OpeningBalanceType.give => 'To give',
  };
}

OpeningBalanceType openingBalanceTypeFromDb(Object? value) {
  return OpeningBalanceType.values.firstWhere(
    (type) => type.name == value,
    orElse: () => OpeningBalanceType.none,
  );
}

/// A derived (never stored) status for an entity balance.
enum BalanceStatus { toGet, toGive, settled }

extension BalanceStatusX on BalanceStatus {
  String get label => switch (this) {
    BalanceStatus.toGet => 'You have to get',
    BalanceStatus.toGive => 'You have to give',
    BalanceStatus.settled => 'Account settled',
  };

  String get shortLabel => switch (this) {
    BalanceStatus.toGet => 'To get',
    BalanceStatus.toGive => 'To give',
    BalanceStatus.settled => 'Settled',
  };

  IconData get icon => switch (this) {
    BalanceStatus.toGet => Icons.south_west_rounded,
    BalanceStatus.toGive => Icons.north_east_rounded,
    BalanceStatus.settled => Icons.check_circle_rounded,
  };
}

BalanceStatus balanceStatusFromSignedPaise(int signedPaise) {
  if (signedPaise > 0) return BalanceStatus.toGet;
  if (signedPaise < 0) return BalanceStatus.toGive;
  return BalanceStatus.settled;
}

enum ReminderStatus { pending, completed }

extension ReminderStatusX on ReminderStatus {
  String get label => switch (this) {
    ReminderStatus.pending => 'Pending',
    ReminderStatus.completed => 'Completed',
  };
}

ReminderStatus reminderStatusFromDb(Object? value) {
  return ReminderStatus.values.firstWhere(
    (status) => status.name == value,
    orElse: () => ReminderStatus.pending,
  );
}

enum RecurrenceFrequency { daily, weekly, monthly, yearly, custom }

extension RecurrenceFrequencyX on RecurrenceFrequency {
  String get label => switch (this) {
    RecurrenceFrequency.daily => 'Daily',
    RecurrenceFrequency.weekly => 'Weekly',
    RecurrenceFrequency.monthly => 'Monthly',
    RecurrenceFrequency.yearly => 'Yearly',
    RecurrenceFrequency.custom => 'Custom days',
  };
}

RecurrenceFrequency recurrenceFrequencyFromDb(Object? value) {
  return RecurrenceFrequency.values.firstWhere(
    (v) => v.name == value,
    orElse: () => RecurrenceFrequency.monthly,
  );
}

enum RecurrenceStatus { active, paused }

extension RecurrenceStatusX on RecurrenceStatus {
  String get label => switch (this) {
    RecurrenceStatus.active => 'Active',
    RecurrenceStatus.paused => 'Paused',
  };
}

RecurrenceStatus recurrenceStatusFromDb(Object? value) {
  return RecurrenceStatus.values.firstWhere(
    (v) => v.name == value,
    orElse: () => RecurrenceStatus.active,
  );
}

enum RecurrenceOccurrenceStatus { pending, generated, skipped }

extension RecurrenceOccurrenceStatusX on RecurrenceOccurrenceStatus {
  String get label => switch (this) {
    RecurrenceOccurrenceStatus.pending => 'Pending',
    RecurrenceOccurrenceStatus.generated => 'Generated',
    RecurrenceOccurrenceStatus.skipped => 'Skipped',
  };
}

RecurrenceOccurrenceStatus recurrenceOccurrenceStatusFromDb(Object? value) {
  return RecurrenceOccurrenceStatus.values.firstWhere(
    (v) => v.name == value,
    orElse: () => RecurrenceOccurrenceStatus.pending,
  );
}
