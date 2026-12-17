import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/excel_export_service.dart';
import 'package:namu/core/services/pdf_export_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/entities/presentation/entity_detail_screen.dart';
import 'package:namu/features/reports/data/report_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_phase3b_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  Future<int> seed() async {
    final eid = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Rahul',
        createdAt: DateTime(2025, 1, 1),
        updatedAt: DateTime(2025, 1, 1),
      ),
    );
    Future<void> tx(
      TransactionType type,
      int amount,
      DateTime date,
      String desc,
    ) => transactions.create(
      entityId: eid,
      type: type,
      amountPaise: amount,
      paymentMode: PaymentMode.upi,
      date: date,
      time: '10:00',
      description: desc,
    );
    await tx(TransactionType.send, 100000, DateTime(2025, 1, 5), 'Jan send');
    await tx(TransactionType.receive, 300000, DateTime(2025, 1, 6), 'Jan recv');
    await tx(TransactionType.send, 500000, DateTime(2025, 2, 5), 'Feb send');
    await tx(TransactionType.receive, 100000, DateTime(2025, 3, 2), 'Mar recv');
    return eid;
  }

  group('Cashflow insights', () {
    test(
      'net, best/worst month, largest and counts are derived from rows',
      () async {
        await seed();
        final report = await ReportRepository(entities, transactions).build(
          ReportFilter(
            preset: ReportDatePreset.custom,
            customStart: DateTime(2025, 1, 1),
            customEnd: DateTime(2025, 3, 31),
          ),
          now: now,
        );

        expect(
          report.cashflowNetPaise,
          -200000,
        ); // 400000 received - 600000 sent
        expect(report.sentCount, 2);
        expect(report.receivedCount, 2);
        expect(report.bestCashflowMonth?.month, DateTime(2025, 1));
        expect(
          report.bestCashflowMonth!.receivedPaise -
              report.bestCashflowMonth!.sentPaise,
          200000,
        );
        expect(report.worstCashflowMonth?.month, DateTime(2025, 2));
        expect(report.largestTransaction?.description, 'Feb send');
        expect(report.largestTransaction?.amountPaise, 500000);
        expect(report.largestSend?.amountPaise, 500000);
        expect(report.largestReceive?.amountPaise, 300000);
        expect(
          report.averageMonthlyNetPaise,
          -200000 ~/ report.monthlySendReceive.length,
        );
      },
    );

    test(
      'sent-only period: cashflow net is negative (hero wording sign)',
      () async {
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
          amountPaise: 75000,
          paymentMode: PaymentMode.upi,
          date: DateTime(2025, 3, 5),
          time: '10:00',
          description: 'Only sent',
        );
        final report = await ReportRepository(entities, transactions).build(
          ReportFilter(
            preset: ReportDatePreset.custom,
            customStart: DateTime(2025, 3, 1),
            customEnd: DateTime(2025, 3, 31),
          ),
          now: now,
        );
        // netPeriodPaise is sent - received (positive here); the hero must use
        // cashflowNetPaise (received - sent) so it says "sent more".
        expect(report.netPeriodPaise, 75000);
        expect(report.cashflowNetPaise, -75000);
        expect(report.receivedCount, 0);
        expect(report.sentCount, 1);
      },
    );
  });

  group('Custom-period statements', () {
    test('filterTransactionsByPeriod is inclusive and open-ended', () async {
      await seed();
      final all = await transactions.query(
        const TransactionFilter(sort: TransactionSort.oldest),
      );

      final feb = filterTransactionsByPeriod(
        all,
        DateTime(2025, 2, 1),
        DateTime(2025, 2, 28),
      );
      expect(feb.map((t) => t.description), ['Feb send']);

      expect(filterTransactionsByPeriod(all, null, null), hasLength(4));
      expect(
        filterTransactionsByPeriod(
          all,
          DateTime(2025, 2, 5),
          null,
        ).map((t) => t.description),
        containsAll(['Feb send', 'Mar recv']),
      );
      expect(
        filterTransactionsByPeriod(
          all,
          null,
          DateTime(2025, 1, 5),
        ).map((t) => t.description),
        ['Jan send'],
      );
    });

    test('period Excel and PDF statements generate with the label', () async {
      final eid = await seed();
      final ledger = (await entities.getLedger(eid))!;
      final all = await transactions.query(
        const TransactionFilter(sort: TransactionSort.oldest),
      );
      final feb = filterTransactionsByPeriod(
        all,
        DateTime(2025, 2, 1),
        DateTime(2025, 2, 28),
      );

      final excel = ExcelExportService.buildEntityWorkbook(
        ledger: ledger,
        transactions: feb,
        periodLabel: '01-02-2025 – 28-02-2025',
      );
      expect(excel.length, greaterThan(100));
      expect(String.fromCharCodes(excel.take(2)), 'PK');

      final pdf = await PdfExportService.buildEntityPdf(
        ledger: ledger,
        transactions: feb,
        periodLabel: '01-02-2025 – 28-02-2025',
      );
      expect(pdf.length, greaterThan(1000));
      expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    });
  });
}
