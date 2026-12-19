import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_transaction.dart';
import 'package:namu/shared/widgets/ledger_tiles.dart';

void main() {
  LedgerTransaction tx({
    String entityName = 'General',
    String? description,
    String? createdBy,
  }) => LedgerTransaction(
    id: 1,
    entityId: 1,
    entityName: entityName,
    entityType: EntityType.person,
    type: TransactionType.send,
    amountPaise: 15000,
    paymentMode: PaymentMode.cash,
    date: DateTime(2026, 5, 4),
    time: '09:15',
    description: description,
    createdBy: createdBy,
    isRecoverable: false,
    createdAt: DateTime(2026, 5, 4),
    updatedAt: DateTime(2026, 5, 4),
  );

  Future<void> pumpTile(WidgetTester tester, Widget tile) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: tile)));
  }

  testWidgets('note becomes the title, entity in parentheses', (tester) async {
    await pumpTile(
      tester,
      TransactionTile(transaction: tx(description: 'Tea / coffee')),
    );
    expect(find.text('Tea / coffee (General)'), findsOneWidget);
    expect(find.text('General'), findsNothing);
  });

  testWidgets('no note keeps the entity name as title', (tester) async {
    await pumpTile(tester, TransactionTile(transaction: tx()));
    expect(find.text('General'), findsOneWidget);
  });

  testWidgets('inside an entity history the note stands alone', (tester) async {
    await pumpTile(
      tester,
      TransactionTile(
        transaction: tx(entityName: 'Rahul', description: 'Loan given'),
        showEntity: false,
      ),
    );
    expect(find.text('Loan given'), findsOneWidget);
    expect(find.textContaining('(Rahul)'), findsNothing);
  });

  testWidgets('virtual-book creator still shows in the subtitle', (
    tester,
  ) async {
    await pumpTile(
      tester,
      TransactionTile(
        transaction: tx(description: 'Lunch', createdBy: 'Asha'),
      ),
    );
    expect(find.text('Lunch (General)'), findsOneWidget);
    expect(find.textContaining('by Asha'), findsOneWidget);
  });
}
