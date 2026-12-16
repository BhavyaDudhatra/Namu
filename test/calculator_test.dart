import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/services/calculator_service.dart';
import 'package:namu/shared/widgets/calculator_sheet.dart';

void main() {
  group('CalculatorService', () {
    test('respects precedence, parentheses and percent', () {
      expect(CalculatorService.evaluate('1+2*3'), 7);
      expect(CalculatorService.evaluate('(1+2)*3'), 9);
      expect(CalculatorService.evaluate('100+20%'), closeTo(100.2, 0.0001));
      expect(CalculatorService.evaluate('10/4'), 2.5);
      expect(CalculatorService.evaluate('-5+3'), -2);
      expect(CalculatorService.evaluate('2*(3+4)/7'), 2);
    });

    test('rejects invalid expressions and division by zero', () {
      for (final bad in ['', '1+', 'abc', '1.2.3', '(1+2', '1/0', '1/\u00d7']) {
        expect(
          () => CalculatorService.evaluate(bad),
          throwsFormatException,
          reason: bad,
        );
      }
    });
  });

  group('CalculatorSheet', () {
    testWidgets('keys build an expression and Use amount returns minor units', (
      tester,
    ) async {
      int? captured;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    captured = await showCalculatorSheet(
                      context,
                      toMinor: (major) => (major * 100).round(),
                      formatMinor: (minor) => 'R$minor',
                    );
                  },
                  child: const Text('Open calculator'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open calculator'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('1'));
      await tester.tap(find.text('2'));
      await tester.tap(find.text('+'));
      await tester.tap(find.text('3'));
      await tester.pump();
      expect(find.textContaining('R1500'), findsOneWidget);

      await tester.ensureVisible(find.text('Use amount'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use amount'));
      await tester.pumpAndSettle();
      expect(captured, 1500);
    });
  });
}
