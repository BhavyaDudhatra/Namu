import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/transactions/presentation/transaction_form_screen.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_obligform_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {
      // Windows may briefly hold the FFI handle; temp cleanup is best-effort.
    }
  });

  Future<void> pumpForm(
    WidgetTester tester,
    TransactionType initialType,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TransactionFormScreen(initialType: initialType),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  group('Transaction obligation options', () {
    testWidgets('send shows only Recoverable / Non-recoverable, mandatory', (
      tester,
    ) async {
      await pumpForm(tester, TransactionType.send);

      expect(find.text('Recoverable'), findsOneWidget);
      expect(find.text('Non-recoverable'), findsOneWidget);
      expect(find.text('I expect to get this money back.'), findsOneWidget);
      // Receive options are never mixed into the send section.
      expect(find.text('Repayable'), findsNothing);
      expect(find.text('Non-repayable'), findsNothing);

      await tester.tap(find.text('Non-recoverable'));
      await tester.pump();
      expect(
        find.text('I do not expect to get this money back.'),
        findsOneWidget,
      );
    });

    testWidgets('receive shows only Non-repayable / Repayable, mandatory', (
      tester,
    ) async {
      await pumpForm(tester, TransactionType.receive);

      expect(find.text('Non-repayable'), findsOneWidget);
      expect(find.text('Repayable'), findsOneWidget);
      expect(find.text('I do not need to return this money.'), findsOneWidget);
      // Send options are never mixed into the receive section.
      expect(find.text('Non-recoverable'), findsNothing);
      expect(find.text('Recoverable'), findsNothing);

      await tester.tap(find.text('Repayable'));
      await tester.pump();
      expect(find.text('I need to return this money.'), findsOneWidget);
      // Repayable reveals due-date fields.
      expect(find.text('Due date (optional)'), findsWidgets);
    });
  });
}
