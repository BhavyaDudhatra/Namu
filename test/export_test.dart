import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/excel_export_service.dart';
import 'package:namu/core/services/excel_import_service.dart';
import 'package:namu/core/services/pdf_export_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/reports/data/report_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  // Needed by rootBundle for the bundled PDF fonts.
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late EntityRepository entities;
  late TransactionRepository transactions;
  final now = DateTime(2025, 3, 10, 14, 5);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_export_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    final activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  test('complete workbook has all required sheets and imports back', () async {
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Rahul Sharma',
        phone: '9876543210',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final businessId = await entities.create(
      LedgerEntity(
        type: EntityType.business,
        name: 'Amit Traders',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 100000,
      paymentMode: PaymentMode.bankTransfer,
      date: now,
      time: '09:15',
      description: 'Loan given',
      location: 'Pune',
    );
    await transactions.create(
      entityId: businessId,
      type: TransactionType.receive,
      amountPaise: 25000,
      paymentMode: PaymentMode.upi,
      date: now,
      time: '18:45',
      description: 'Invoice payment',
    );

    final ledgers = await entities.getLedgers();
    final rows = await transactions.query(const TransactionFilter());
    final bytes = ExcelExportService.buildCompleteWorkbook(
      transactions: rows,
      ledgers: ledgers,
    );

    final workbook = Excel.decodeBytes(bytes);
    expect(
      workbook.tables.keys,
      containsAll([
        'All Transactions',
        'People Ledger',
        'Business Ledger',
        'Outstanding Balances',
        'Financial Summary',
      ]),
    );

    await AppDatabase.instance.clearAllData();
    final importer = ExcelImportService(entities, transactions);
    final result = await importer.import(bytes);
    expect(result.failed, 0, reason: result.messages.join('\n'));
    expect(result.imported, 2);
    expect(await transactions.count(), 2);

    final importedLedgers = await entities.getLedgers();
    expect(importedLedgers, hasLength(2));
    final rahul = importedLedgers.firstWhere(
      (ledger) => ledger.entity.name == 'Rahul Sharma',
    );
    expect(rahul.outstandingPaise, 100000);
    final amit = importedLedgers.firstWhere(
      (ledger) => ledger.entity.name == 'Amit Traders',
    );
    expect(amit.outstandingPaise, -25000);
    expect(amit.entity.type, EntityType.business);

    final importedRows = await transactions.query(const TransactionFilter());
    final loan = importedRows.firstWhere((row) => row.isSend);
    expect(loan.amountPaise, 100000);
    expect(loan.paymentMode, PaymentMode.bankTransfer);
    expect(loan.time, '09:15');
    expect(loan.description, 'Loan given');
    expect(loan.location, 'Pune');

    // Re-importing the same workbook must not create duplicates.
    final second = await importer.import(bytes);
    expect(second.imported, 0);
    expect(second.skippedDuplicates, 2);
    expect(await transactions.count(), 2);
  });

  test('report and entity PDFs are generated with bundled fonts', () async {
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Rahul Sharma',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 75000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '10:30',
      description: 'Advance',
    );

    final report = await ReportRepository(
      entities,
      transactions,
    ).build(const ReportFilter(preset: ReportDatePreset.allTime));
    expect(report.transactionCount, 1);
    expect(report.totalSentPaise, 75000);
    expect(report.entityLedgers.single.outstandingPaise, 75000);

    final reportPdf = await PdfExportService.buildReportPdf(report);
    expect(reportPdf.length, greaterThan(1000));
    expect(String.fromCharCodes(reportPdf.take(4)), '%PDF');

    final ledger = report.entityLedgers.single;
    final entityPdf = await PdfExportService.buildEntityPdf(
      ledger: ledger,
      transactions: report.transactions,
    );
    expect(entityPdf.length, greaterThan(1000));
    expect(String.fromCharCodes(entityPdf.take(4)), '%PDF');
  });
}
