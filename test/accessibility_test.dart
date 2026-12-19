import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_transaction.dart';
import 'package:namu/shared/models/overdue.dart';
import 'package:namu/shared/widgets/charts.dart';
import 'package:namu/shared/widgets/common.dart';
import 'package:namu/shared/widgets/ledger_tiles.dart';

void main() {
  group('Accessibility semantics', () {
    testWidgets('MoneyText exposes a spoken rupee label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: MoneyText(-125000))),
      );
      expect(find.bySemanticsLabel(RegExp('minus')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('rupees')), findsWidgets);
    });

    testWidgets('TransactionTile labels its direction icon', (tester) async {
      final tx = LedgerTransaction(
        id: 1,
        entityId: 1,
        entityName: 'Rahul',
        entityType: EntityType.person,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.upi,
        date: DateTime(2025, 3, 1),
        time: '10:00',
        createdAt: DateTime(2025, 3, 1),
        updatedAt: DateTime(2025, 3, 1),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TransactionTile(transaction: tx)),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('Sent')), findsWidgets);
    });

    testWidgets('Aging chart exposes a text summary', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: AgingBucketsChart(
              summary: AgingSummary(
                notDuePaise: 100000,
                notDueCount: 2,
                overdue0To30Paise: 50000,
                overdue0To30Count: 1,
              ),
            ),
          ),
        ),
      );
      expect(
        find.bySemanticsLabel(RegExp('Outstanding aging')),
        findsOneWidget,
      );
    });
  });
}
