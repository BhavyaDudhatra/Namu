import 'package:flutter_test/flutter_test.dart';
import 'package:namu/features/dashboard/data/quick_spends.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_transaction.dart';

void main() {
  group('Quick spend presets', () {
    test('labels and descriptions are unique and non-empty', () {
      final labels = quickSpendPresets.map((p) => p.label).toList();
      final descriptions = quickSpendPresets.map((p) => p.description).toList();
      expect(labels.toSet(), hasLength(labels.length));
      expect(descriptions.toSet(), hasLength(descriptions.length));
      for (final preset in quickSpendPresets) {
        expect(preset.label.trim(), isNotEmpty);
        expect(preset.description.trim(), isNotEmpty);
        expect(QuickSpendIcons.isValid(preset.iconName), isTrue);
      }
      // The everyday tiles the feature exists for.
      expect(labels, containsAll(['Lunch', 'Shoes', 'Tea']));
    });

    test('draft is a non-recoverable send against General entity', () {
      final draft = quickSpendPresets.first.draftFor(generalEntityId: 42);
      expect(draft.entityId, 42);
      expect(draft.type, TransactionType.send);
      // Small buys must not create "to get back" balances.
      expect(draft.isRecoverable, isFalse);
      expect(draft.isRepayable, isFalse);
      expect(draft.description, quickSpendPresets.first.description);
      expect(draft.amountPaise, 0); // nothing remembered yet
      expect(draft.paymentModeKey, PaymentMode.cash.name);
      expect(draft.currencyCode, 'INR');
    });

    test('draft reuses the last amount for the same preset', () {
      final shoes = quickSpendPresets.firstWhere((p) => p.label == 'Shoes');
      final draft = shoes.draftFor(generalEntityId: 7, lastAmountPaise: 149900);
      expect(draft.amountPaise, 149900);
      expect(draft.description, 'Shoes');
    });
  });

  group('Persisted quick spends', () {
    test('draft uses the stored amount and icon key', () {
      final now = DateTime(2026, 1, 2, 3, 4);
      final spend = QuickSpend(
        id: 1,
        label: 'Lunch',
        description: 'Lunch',
        iconName: 'restaurant',
        amountPaise: 12550,
        sortOrder: 0,
        createdAt: now,
        updatedAt: now,
      );
      final draft = spend.draftFor(generalEntityId: 9);
      expect(spend.icon, QuickSpendIcons.iconFor('restaurant'));
      expect(draft.entityId, 9);
      expect(draft.amountPaise, 12550);
      expect(draft.description, 'Lunch');
      expect(draft.isRecoverable, isFalse);
      expect(spend.toMap()['amount_paise'], 12550);
      expect(spend.toMap()['is_deleted'], 0);
    });

    test('map decoding tolerates older rows without amount or flags', () {
      final spend = QuickSpend.fromMap({
        'id': 7,
        'label': 'Old preset',
        'description': 'Old preset',
        'icon_name': 'unknown-icon',
      });
      expect(spend.amountPaise, 0);
      expect(spend.isDeleted, isFalse);
      expect(spend.icon, QuickSpendIcons.iconFor('payments'));
    });
  });

  group('Transaction syncShortId', () {
    LedgerTransaction txWithSyncId(String? syncId) => LedgerTransaction(
      id: 5,
      entityId: 1,
      entityName: 'General',
      entityType: EntityType.person,
      type: TransactionType.send,
      amountPaise: 15000,
      paymentMode: PaymentMode.cash,
      date: DateTime(2025, 3, 10),
      time: '12:30',
      createdAt: DateTime(2025, 3, 10, 12, 30),
      updatedAt: DateTime(2025, 3, 10, 12, 30),
      syncId: syncId,
    );

    test('shortens long IDs, keeps short ones, dashes when missing', () {
      expect(
        txWithSyncId('123e4567-e89b-42d3-a456-426614174000').syncShortId,
        '123e4567-e89b…',
      );
      expect(txWithSyncId('abc').syncShortId, 'abc');
      expect(txWithSyncId(null).syncShortId, '—');
      expect(txWithSyncId('  ').syncShortId, '—');
    });
  });
}
