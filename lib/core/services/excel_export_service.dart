import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../../core/services/finance_service.dart';
import '../../core/utils/app_date.dart';
import '../../core/utils/money.dart';
import '../../shared/models/enums.dart';
import '../../shared/models/ledger_entity.dart';
import '../../shared/models/ledger_transaction.dart';
import '../../shared/models/report_data.dart';

/// Generates real .xlsx workbooks. Amounts are exported as numeric rupees
/// (with two decimals) while all textual dates stay in DD-MM-YYYY format so
/// they round-trip cleanly through the import feature.
class ExcelExportService {
  ExcelExportService._();

  static final ExcelColor _headerBackground = ExcelColor.fromHexString(
    '#0E7C66',
  );
  static final ExcelColor _headerText = ExcelColor.fromHexString('#FFFFFF');

  static Uint8List buildTransactionsWorkbook({
    required List<LedgerTransaction> transactions,
    String title = 'Transactions',
    ReportData? report,
  }) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    _transactionsSheet(excel, title, transactions);
    _summarySheet(
      excel,
      title: title,
      transactions: transactions,
      ledgers: const [],
      report: report,
    );
    return _encode(excel);
  }

  static Uint8List buildEntityWorkbook({
    required EntityLedger ledger,
    required List<LedgerTransaction> transactions,
    String? periodLabel,
  }) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    _entitySheet(excel, ledger, periodLabel: periodLabel);
    _transactionsSheet(excel, 'Transactions', transactions);
    _summarySheet(
      excel,
      title: 'Entity statement',
      transactions: transactions,
      ledgers: [ledger],
    );
    return _encode(excel);
  }

  static Uint8List buildOutstandingWorkbook({
    required List<EntityLedger> ledgers,
    String title = 'Outstanding balances',
  }) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    _outstandingSheet(excel, 'Outstanding Balances', ledgers);
    final people = ledgers
        .where((ledger) => ledger.entity.type == EntityType.person)
        .toList();
    final businesses = ledgers
        .where((ledger) => ledger.entity.type == EntityType.business)
        .toList();
    if (people.isNotEmpty) {
      _ledgerSheet(excel, 'People Ledger', people);
    }
    if (businesses.isNotEmpty) {
      _ledgerSheet(excel, 'Business Ledger', businesses);
    }
    _summarySheet(
      excel,
      title: title,
      transactions: const [],
      ledgers: ledgers,
    );
    return _encode(excel);
  }

  static Uint8List buildCompleteWorkbook({
    required List<LedgerTransaction> transactions,
    required List<EntityLedger> ledgers,
  }) {
    final excel = Excel.createExcel();
    excel.delete('Sheet1');
    _transactionsSheet(excel, 'All Transactions', transactions);
    _ledgerSheet(
      excel,
      'People Ledger',
      ledgers
          .where((ledger) => ledger.entity.type == EntityType.person)
          .toList(),
    );
    _ledgerSheet(
      excel,
      'Business Ledger',
      ledgers
          .where((ledger) => ledger.entity.type == EntityType.business)
          .toList(),
    );
    _outstandingSheet(excel, 'Outstanding Balances', ledgers);
    _summarySheet(
      excel,
      title: 'Complete NAMU export',
      transactions: transactions,
      ledgers: ledgers,
    );
    return _encode(excel);
  }

  static String transactionsFileName(String prefix) =>
      '${_safe(prefix)}_${_stamp()}.xlsx';

  static String completeFileName() => 'NAMU_complete_${_stamp()}.xlsx';

  static String entityFileName(String name) =>
      'NAMU_${_safe(name)}_ledger_${_stamp()}.xlsx';

  // ----------------------------------------------------------------- sheets

  static void _transactionsSheet(
    Excel excel,
    String name,
    List<LedgerTransaction> transactions,
  ) {
    final sheet = excel[name];
    const headers = [
      'Transaction ID',
      'Entity Name',
      'Entity Type',
      'Transaction Type',
      'Amount (₹)',
      'Currency',
      'Original Amount',
      'Exchange Rate',
      'Payment Mode',
      'Date',
      'Time',
      'Description',
      'Location',
      'Will Get Back',
      'Obligation',
      'Need to Repay',
      'Due Date',
      'Expected Return/Repayment',
      'Category',
      'Tags',
    ];
    sheet.appendRow(headers.map(TextCellValue.new).toList());
    _styleHeader(sheet, 0, headers.length);

    for (final transaction in transactions) {
      sheet.appendRow([
        TextCellValue(transaction.reference),
        TextCellValue(transaction.entityName),
        TextCellValue(transaction.entityType.label),
        TextCellValue(transaction.type.label),
        DoubleCellValue(transaction.amountPaise / 100),
        TextCellValue(transaction.currencyCode),
        TextCellValue(
          transaction.originalAmountMinor == null
              ? ''
              : (transaction.originalAmountMinor! /
                        _minorFactor(transaction.currencyCode))
                    .toStringAsFixed(
                      FinanceService.minorUnitExponent(
                        transaction.currencyCode,
                      ),
                    ),
        ),
        TextCellValue(_exchangeRateLabel(transaction)),
        TextCellValue(transaction.paymentModeLabel),
        TextCellValue(transaction.dateLabel),
        TextCellValue(transaction.time),
        TextCellValue(transaction.description ?? ''),
        TextCellValue(transaction.location ?? ''),
        TextCellValue(
          transaction.isSend ? (transaction.isRecoverable ? 'Yes' : 'No') : '',
        ),
        TextCellValue(transaction.obligationLabel),
        TextCellValue(
          transaction.isSend ? '' : (transaction.isRepayable ? 'Yes' : 'No'),
        ),
        TextCellValue(
          transaction.dueDate == null
              ? ''
              : AppDate.displayDate(transaction.dueDate!),
        ),
        TextCellValue(
          transaction.expectedReturnDate == null
              ? ''
              : AppDate.displayDate(transaction.expectedReturnDate!),
        ),
        TextCellValue(transaction.categoryLabel),
        TextCellValue(transaction.tags.isEmpty ? '' : transaction.tagsLabel),
      ]);
      final rowIndex = sheet.maxRows - 1;
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: rowIndex))
          .cellStyle = CellStyle(
        numberFormat: NumFormat.standard_2,
      );
    }

    _widths(sheet, [
      18,
      26,
      12,
      16,
      16,
      10,
      15,
      13,
      18,
      14,
      10,
      38,
      24,
      11,
      18,
      13,
      14,
      20,
      16,
      26,
    ]);
  }

  static void _ledgerSheet(
    Excel excel,
    String name,
    List<EntityLedger> ledgers,
  ) {
    final sheet = excel[name];
    const headers = [
      'Entity ID',
      'Name',
      'Phone',
      'Email',
      'Opening Balance (₹)',
      'Opening Type',
      'Total Sent (₹)',
      'Total Received (₹)',
      'Recoverable Sent (₹)',
      'Receivable Outstanding (₹)',
      'Repayable Received (₹)',
      'Payable Outstanding (₹)',
      'Net Outstanding (₹)',
      'Status',
      'Transactions',
      'Archived',
    ];
    sheet.appendRow(headers.map(TextCellValue.new).toList());
    _styleHeader(sheet, 0, headers.length);

    for (final ledger in ledgers) {
      final entity = ledger.entity;
      sheet.appendRow([
        IntCellValue(entity.id ?? 0),
        TextCellValue(entity.displayName),
        TextCellValue(entity.phone ?? ''),
        TextCellValue(entity.email ?? ''),
        DoubleCellValue(entity.openingBalancePaise / 100),
        TextCellValue(entity.openingBalanceType.shortLabel),
        DoubleCellValue(ledger.totalSentPaise / 100),
        DoubleCellValue(ledger.totalReceivedPaise / 100),
        DoubleCellValue(ledger.recoverableSentPaise / 100),
        DoubleCellValue(ledger.recoverablePrincipalOutstandingPaise / 100),
        DoubleCellValue(ledger.repayableReceivedPaise / 100),
        DoubleCellValue(ledger.payableOutstandingPaise / 100),
        DoubleCellValue(ledger.outstandingPaise / 100),
        TextCellValue(ledger.status.shortLabel),
        IntCellValue(ledger.transactionCount),
        TextCellValue(entity.isArchived ? 'Yes' : 'No'),
      ]);
      final rowIndex = sheet.maxRows - 1;
      for (final column in [4, 6, 7, 8, 9, 10, 11]) {
        sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: column,
                rowIndex: rowIndex,
              ),
            )
            .cellStyle = CellStyle(
          numberFormat: NumFormat.standard_2,
        );
      }
    }
    _widths(sheet, [
      10,
      28,
      16,
      28,
      18,
      14,
      16,
      18,
      18,
      22,
      20,
      20,
      18,
      12,
      14,
      10,
    ]);
  }

  static void _outstandingSheet(
    Excel excel,
    String name,
    List<EntityLedger> ledgers,
  ) {
    final sheet = excel[name];
    const headers = [
      'Entity',
      'Type',
      'Phone',
      'Status',
      'Net Outstanding (₹)',
      'Receivable Outstanding (₹)',
      'Payable Outstanding (₹)',
      'Total Sent (₹)',
      'Total Received (₹)',
      'Transactions',
      'Archived',
    ];
    sheet.appendRow(headers.map(TextCellValue.new).toList());
    _styleHeader(sheet, 0, headers.length);

    final ordered = [...ledgers]
      ..sort((a, b) => b.outstandingPaise.compareTo(a.outstandingPaise));
    for (final ledger in ordered) {
      final entity = ledger.entity;
      sheet.appendRow([
        TextCellValue(entity.displayName),
        TextCellValue(entity.type.label),
        TextCellValue(entity.phone ?? ''),
        TextCellValue(ledger.status.shortLabel),
        DoubleCellValue(ledger.outstandingPaise / 100),
        DoubleCellValue(ledger.recoverablePrincipalOutstandingPaise / 100),
        DoubleCellValue(ledger.payableOutstandingPaise / 100),
        DoubleCellValue(ledger.totalSentPaise / 100),
        DoubleCellValue(ledger.totalReceivedPaise / 100),
        IntCellValue(ledger.transactionCount),
        TextCellValue(entity.isArchived ? 'Yes' : 'No'),
      ]);
      final rowIndex = sheet.maxRows - 1;
      for (final column in [4, 5, 6, 7, 8]) {
        sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: column,
                rowIndex: rowIndex,
              ),
            )
            .cellStyle = CellStyle(
          numberFormat: NumFormat.standard_2,
        );
      }
    }
    _widths(sheet, [28, 12, 16, 14, 18, 22, 20, 16, 18, 14, 10]);
  }

  static void _entitySheet(
    Excel excel,
    EntityLedger ledger, {
    String? periodLabel,
  }) {
    final sheet = excel['Statement'];
    final entity = ledger.entity;
    sheet.appendRow([TextCellValue('NAMU — Entity statement')]);
    _styleHeader(sheet, 0, 2);
    sheet.appendRow([TextCellValue('Generated'), TextCellValue(_nowLabel())]);
    if (periodLabel != null) {
      sheet.appendRow([TextCellValue('Period'), TextCellValue(periodLabel)]);
    }
    sheet.appendRow([TextCellValue('Name'), TextCellValue(entity.displayName)]);
    sheet.appendRow([TextCellValue('Type'), TextCellValue(entity.type.label)]);
    sheet.appendRow([
      TextCellValue('Phone'),
      TextCellValue(entity.phone ?? ''),
    ]);
    sheet.appendRow([
      TextCellValue('Email'),
      TextCellValue(entity.email ?? ''),
    ]);
    sheet.appendRow([
      TextCellValue('Address'),
      TextCellValue(entity.address ?? ''),
    ]);
    sheet.appendRow([
      TextCellValue('Opening balance'),
      TextCellValue(
        entity.hasOpeningBalance
            ? '${Money.format(entity.openingBalancePaise)} '
                  '(${entity.openingBalanceType.shortLabel})'
            : 'None',
      ),
    ]);
    sheet.appendRow([
      TextCellValue('Total sent'),
      DoubleCellValue(ledger.totalSentPaise / 100),
    ]);
    sheet.appendRow([
      TextCellValue('Total received'),
      DoubleCellValue(ledger.totalReceivedPaise / 100),
    ]);
    sheet.appendRow([
      TextCellValue('Receivable outstanding (lent, not yet repaid)'),
      DoubleCellValue(ledger.recoverablePrincipalOutstandingPaise / 100),
    ]);
    sheet.appendRow([
      TextCellValue('Payable outstanding (borrowed, still to repay)'),
      DoubleCellValue(ledger.payableOutstandingPaise / 100),
    ]);
    sheet.appendRow([
      TextCellValue('Net outstanding'),
      DoubleCellValue(ledger.outstandingPaise / 100),
    ]);
    sheet.appendRow([
      TextCellValue('Status'),
      TextCellValue(ledger.status.label),
    ]);
    _widths(sheet, [24, 50]);
  }

  static void _summarySheet(
    Excel excel, {
    required String title,
    required List<LedgerTransaction> transactions,
    required List<EntityLedger> ledgers,
    ReportData? report,
  }) {
    final sheet = excel['Financial Summary'];
    final sent =
        report?.totalSentPaise ??
        transactions
            .where((t) => t.isSend)
            .fold<int>(0, (sum, t) => sum + t.amountPaise);
    final received =
        report?.totalReceivedPaise ??
        transactions
            .where((t) => !t.isSend)
            .fold<int>(0, (sum, t) => sum + t.amountPaise);
    var toGet = 0;
    var toGive = 0;
    var receivablePrincipal = 0;
    var payablePrincipal = 0;
    for (final ledger in ledgers) {
      if (ledger.outstandingPaise > 0) {
        toGet += ledger.outstandingPaise;
      } else {
        toGive += -ledger.outstandingPaise;
      }
      receivablePrincipal += ledger.recoverablePrincipalOutstandingPaise;
      payablePrincipal += ledger.payableOutstandingPaise;
    }

    final rows = <List<CellValue?>>[
      [TextCellValue('NAMU — Financial Summary'), TextCellValue('')],
      [TextCellValue('Report'), TextCellValue(title)],
      [TextCellValue('Generated'), TextCellValue(_nowLabel())],
      if (report != null) ...[
        [TextCellValue('Period'), TextCellValue(report.filter.label)],
        if (report.filter.entityType != null)
          [
            TextCellValue('Entity type'),
            TextCellValue(report.filter.entityType!.label),
          ],
      ],
      [TextCellValue('Total sent'), DoubleCellValue(sent / 100)],
      [TextCellValue('Total received'), DoubleCellValue(received / 100)],
      [
        TextCellValue('Net (sent − received)'),
        DoubleCellValue((sent - received) / 100),
      ],
      [
        TextCellValue('Transactions'),
        IntCellValue(report?.transactionCount ?? transactions.length),
      ],
      if (ledgers.isNotEmpty) ...[
        [TextCellValue('Entities'), IntCellValue(ledgers.length)],
        [TextCellValue('Total to get'), DoubleCellValue(toGet / 100)],
        [TextCellValue('Total to give'), DoubleCellValue(toGive / 100)],
        [
          TextCellValue('Receivables still to get back'),
          DoubleCellValue(receivablePrincipal / 100),
        ],
        [
          TextCellValue('Payables still to repay'),
          DoubleCellValue(payablePrincipal / 100),
        ],
        [
          TextCellValue('Net outstanding'),
          DoubleCellValue((toGet - toGive) / 100),
        ],
      ],
    ];
    for (final row in rows) {
      sheet.appendRow(row);
    }
    _styleHeader(sheet, 0, 2);
    for (var i = 1; i < rows.length; i++) {
      final value = rows[i][1];
      if (value is DoubleCellValue) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: i))
            .cellStyle = CellStyle(
          numberFormat: NumFormat.standard_2,
        );
      }
    }
    _widths(sheet, [30, 44]);
  }

  // ---------------------------------------------------------------- helpers

  static void _styleHeader(Sheet sheet, int rowIndex, int columns) {
    for (var column = 0; column < columns; column++) {
      sheet
          .cell(
            CellIndex.indexByColumnRow(columnIndex: column, rowIndex: rowIndex),
          )
          .cellStyle = CellStyle(
        bold: true,
        backgroundColorHex: _headerBackground,
        fontColorHex: _headerText,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        textWrapping: TextWrapping.WrapText,
      );
    }
  }

  static void _widths(Sheet sheet, List<double> widths) {
    for (var i = 0; i < widths.length; i++) {
      sheet.setColumnWidth(i, widths[i]);
    }
  }

  static Uint8List _encode(Excel excel) {
    final bytes = excel.encode();
    if (bytes == null) {
      throw StateError('Excel encoder returned no data.');
    }
    return Uint8List.fromList(bytes);
  }

  static int _minorFactor(String code) {
    var factor = 1;
    for (var i = 0; i < FinanceService.minorUnitExponent(code); i++) {
      factor *= 10;
    }
    return factor;
  }

  static String _exchangeRateLabel(LedgerTransaction transaction) {
    final rateMicro = transaction.currencyRateMicro;
    if (rateMicro == null || transaction.currencyCode == 'INR') return '';
    final inrPerMajor =
        rateMicro / 1000000 * _minorFactor(transaction.currencyCode) / 100;
    return inrPerMajor.toStringAsFixed(4);
  }

  static String _nowLabel() {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(now.day)}-${two(now.month)}-${now.year} '
        '${two(now.hour)}:${two(now.minute)}';
  }

  static String _stamp() {
    final now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year}${two(now.month)}${two(now.day)}_'
        '${two(now.hour)}${two(now.minute)}';
  }

  static String _safe(String value) {
    final cleaned = value
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*\s]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return cleaned.isEmpty ? 'NAMU' : cleaned;
  }
}
