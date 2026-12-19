import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/csv_import_service.dart';
import 'package:namu/core/services/csv_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/settings/data/settings_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late SettingsRepository settings;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_phase3_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    settings = SettingsRepository(AppDatabase.instance);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Saved report filters', () {
    test('model round-trips preset, custom dates and entity type', () {
      final saved = SavedReportFilter(
        name: 'People in March',
        filter: ReportFilter(
          preset: ReportDatePreset.custom,
          customStart: DateTime(2025, 3, 1),
          customEnd: DateTime(2025, 3, 31),
          entityType: EntityType.person,
        ),
      );
      final restored = SavedReportFilter.fromMap(saved.toMap());
      expect(restored.name, 'People in March');
      expect(restored.filter.preset, ReportDatePreset.custom);
      expect(restored.filter.customStart, DateTime(2025, 3, 1));
      expect(restored.filter.customEnd, DateTime(2025, 3, 31));
      expect(restored.filter.entityType, EntityType.person);
    });

    test('add, replace by name and delete persist in settings', () async {
      expect(await settings.savedReportFilters(), isEmpty);

      await settings.addSavedReportFilter(
        'This month',
        const ReportFilter(preset: ReportDatePreset.thisMonth),
      );
      await settings.addSavedReportFilter(
        'Businesses this year',
        const ReportFilter(
          preset: ReportDatePreset.thisYear,
          entityType: EntityType.business,
        ),
      );
      // Same name (different case) replaces instead of duplicating.
      await settings.addSavedReportFilter(
        'this MONTH',
        const ReportFilter(preset: ReportDatePreset.today),
      );

      final saved = await settings.savedReportFilters();
      expect(saved, hasLength(2));
      expect(
        saved
            .firstWhere((s) => s.name.toLowerCase() == 'this month')
            .filter
            .preset,
        ReportDatePreset.today,
      );

      await settings.deleteSavedReportFilter('Businesses this year');
      final afterDelete = await settings.savedReportFilters();
      expect(afterDelete, hasLength(1));
      expect(afterDelete.single.name.toLowerCase(), 'this month');
    });
  });

  group('CSV', () {
    test('parser handles quoted commas, doubled quotes and CRLF', () {
      final rows = CsvService.parseCsv(
        'Name,Note\r\n"Rahul, S","He said ""hi"""\r\nPlain,Simple\n',
      );
      expect(rows, [
        ['Name', 'Note'],
        ['Rahul, S', 'He said "hi"'],
        ['Plain', 'Simple'],
      ]);
    });

    test('builder escapes and round-trips through the parser', () {
      final source = [
        ['a,b', 'say "x"', 'line1\nline2', 'plain'],
        ['1', '2', '3', '4'],
      ];
      final text = CsvService.buildCsv(source);
      expect(CsvService.parseCsv(text), source);
    });

    test('transactions CSV round-trips flags and due dates', () async {
      final eid = await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Rahul',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 100000,
        paymentMode: PaymentMode.upi,
        date: DateTime(2025, 3, 1),
        time: '10:00',
        description: 'Loan, with comma',
        dueDate: DateTime(2025, 4, 1),
      );
      await transactions.create(
        entityId: eid,
        type: TransactionType.receive,
        amountPaise: 300000,
        paymentMode: PaymentMode.cash,
        date: DateTime(2025, 3, 2),
        time: '11:00',
        description: 'Borrowed',
        isRepayable: true,
        dueDate: DateTime(2025, 5, 1),
      );

      final rows = await transactions.query(
        const TransactionFilter(sort: TransactionSort.oldest),
      );
      final csv = CsvService.transactionsToCsv(rows);
      expect(csv, contains('Loan'));

      await AppDatabase.instance.clearAllData();
      final importer = CsvImportService(entities, transactions);
      final result = await importer.importText(csv);
      expect(result.failed, 0, reason: result.messages.join('\n'));
      expect(result.imported, 2);

      final imported = await transactions.query(
        const TransactionFilter(sort: TransactionSort.oldest),
      );
      final loan = imported.firstWhere((t) => t.isSend);
      expect(loan.description, 'Loan, with comma');
      expect(loan.isRecoverable, isTrue);
      expect(loan.dueDate, DateTime(2025, 4, 1));
      final borrow = imported.firstWhere((t) => !t.isSend);
      expect(borrow.isRepayable, isTrue);
      expect(borrow.dueDate, DateTime(2025, 5, 1));

      // Re-import is duplicate-safe.
      final again = await importer.importText(csv);
      expect(again.imported, 0);
      expect(again.skippedDuplicates, 2);
    });
  });
}
