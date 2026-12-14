import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/shared/widgets/common.dart';

void main() {
  testWidgets('MoneyText renders Indian currency formatting', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MoneyText(10000000, showSign: true),
        ),
      ),
    );

    expect(find.textContaining('1,00,000.00'), findsOneWidget);
    expect(find.textContaining('+'), findsOneWidget);
  });
}
