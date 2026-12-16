import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../shared/models/enums.dart';
import '../../shared/models/ledger_entity.dart';
import '../../shared/models/ledger_transaction.dart';
import '../../shared/models/report_data.dart';
import '../utils/app_date.dart';
import '../utils/money.dart';

/// Branded, print-ready PDF statements generated fully offline.
class PdfExportService {
  PdfExportService._();

  static pw.Font? _regular;
  static pw.Font? _bold;

  static const PdfColor _emerald = PdfColor.fromInt(0xFF0E7C66);
  static const PdfColor _emeraldDark = PdfColor.fromInt(0xFF075A4A);
  static const PdfColor _gold = PdfColor.fromInt(0xFFC9A227);
  static const PdfColor _ink = PdfColor.fromInt(0xFF10241E);
  static const PdfColor _muted = PdfColor.fromInt(0xFF5F756D);
  static const PdfColor _line = PdfColor.fromInt(0xFFDDE7E1);
  static const PdfColor _surface = PdfColor.fromInt(0xFFF4F8F5);
  static const PdfColor _send = PdfColor.fromInt(0xFFB84F38);
  static const PdfColor _receive = PdfColor.fromInt(0xFF12795E);

  static Future<void> _ensureFonts() async {
    if (_regular != null && _bold != null) return;
    final regularData = await rootBundle.load(
      'assets/fonts/NotoSans-Regular.ttf',
    );
    final boldData = await rootBundle.load('assets/fonts/NotoSans-Bold.ttf');
    _regular = pw.Font.ttf(regularData);
    _bold = pw.Font.ttf(boldData);
  }

  static Future<Uint8List> buildReportPdf(ReportData report) async {
    await _ensureFonts();
    final document = pw.Document(
      title: 'NAMU financial report',
      author: 'NAMU',
      subject: report.filter.label,
      theme: pw.ThemeData.withFont(base: _regular, bold: _bold),
    );
    final sent = report.totalSentPaise;
    final received = report.totalReceivedPaise;

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 30, 30, 30),
        header: (context) => _pageHeader(context, 'Financial Report'),
        footer: _pageFooter,
        build: (context) => [
          _titleBlock(
            title: 'Financial report',
            subtitle: report.filter.label,
            meta:
                '${report.filter.entityType?.label ?? 'All entities'} · '
                'Generated ${_dateTime(report.generatedAt)}',
          ),
          pw.SizedBox(height: 16),
          _summaryGrid([
            _SummaryCell('Total sent', Money.format(sent), _send),
            _SummaryCell('Total received', Money.format(received), _receive),
            _SummaryCell(
              'Net period',
              Money.format(sent - received),
              sent >= received ? _send : _receive,
            ),
            _SummaryCell(
              'Transactions',
              Money.count(report.transactionCount),
              _emerald,
            ),
          ]),
          pw.SizedBox(height: 16),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: _outstandingBox(
                  'Receivables — lent, to get back',
                  Money.format(report.totalReceivablesPaise),
                  report.receivables.length,
                  _receive,
                ),
              ),
              pw.SizedBox(width: 10),
              pw.Expanded(
                child: _outstandingBox(
                  'Payables — borrowed, to repay',
                  Money.format(report.totalPayablesPaise),
                  report.payables.length,
                  _send,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 20),
          _sectionHeading('Transactions in period'),
          pw.SizedBox(height: 8),
          _transactionsTable(report.transactions),
          pw.SizedBox(height: 12),
          _totalsRow(sent, received),
          if (report.receivables.isNotEmpty || report.payables.isNotEmpty) ...[
            pw.SizedBox(height: 22),
            _sectionHeading('Outstanding balances (all time)'),
            pw.SizedBox(height: 8),
            _outstandingTable(report.entityLedgers),
          ],
          if (report.paymentModes.isNotEmpty) ...[
            pw.SizedBox(height: 22),
            _sectionHeading('Payment mode breakdown'),
            pw.SizedBox(height: 8),
            _paymentModeTable(report.paymentModes),
          ],
        ],
      ),
    );
    return document.save();
  }

  static Future<Uint8List> buildEntityPdf({
    required EntityLedger ledger,
    required List<LedgerTransaction> transactions,
    String? periodLabel,
  }) async {
    final periodSent = transactions
        .where((t) => t.isSend)
        .fold<int>(0, (sum, t) => sum + t.amountPaise);
    final periodReceived = transactions
        .where((t) => !t.isSend)
        .fold<int>(0, (sum, t) => sum + t.amountPaise);
    await _ensureFonts();
    final entity = ledger.entity;
    final document = pw.Document(
      title: 'NAMU statement — ${entity.displayName}',
      author: 'NAMU',
      theme: pw.ThemeData.withFont(base: _regular, bold: _bold),
    );

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(30, 30, 30, 30),
        header: (context) => _pageHeader(context, 'Account Statement'),
        footer: _pageFooter,
        build: (context) => [
          _titleBlock(
            title: entity.displayName,
            subtitle:
                '${entity.type.label} account statement · '
                '${entity.isArchived ? 'Archived' : 'Active'}'
                '${periodLabel == null ? '' : ' · $periodLabel'}',
            meta: 'Generated ${_dateTime(DateTime.now())}',
          ),
          pw.SizedBox(height: 16),
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: _surface,
              borderRadius: pw.BorderRadius.circular(10),
              border: pw.Border.all(color: _line),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  flex: 3,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      _kv('Phone', entity.phone ?? '—'),
                      _kv('Email', entity.email ?? '—'),
                      _kv('Address', entity.address ?? '—'),
                      _kv('Notes', entity.notes ?? '—'),
                    ],
                  ),
                ),
                pw.SizedBox(width: 16),
                pw.Expanded(
                  flex: 2,
                  child: pw.Container(
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: _emeraldDark,
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          ledger.status.label.toUpperCase(),
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 8,
                            letterSpacing: 0.5,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          Money.format(ledger.outstandingPaise.abs()),
                          style: pw.TextStyle(
                            color: PdfColors.white,
                            fontSize: 20,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 7),
                        pw.Text(
                          'Opening: ${entity.hasOpeningBalance ? '${Money.format(entity.openingBalancePaise)} (${entity.openingBalanceType.shortLabel})' : 'None'}',
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xFFDDF1E8),
                            fontSize: 8,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Sent: ${Money.format(ledger.totalSentPaise)}',
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xFFDDF1E8),
                            fontSize: 8,
                          ),
                        ),
                        pw.Text(
                          'Received: ${Money.format(ledger.totalReceivedPaise)}',
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xFFDDF1E8),
                            fontSize: 8,
                          ),
                        ),
                        pw.Text(
                          'Receivable due: ${Money.format(ledger.recoverablePrincipalOutstandingPaise)}',
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xFFDDF1E8),
                            fontSize: 8,
                          ),
                        ),
                        pw.Text(
                          'Payable due: ${Money.format(ledger.payableOutstandingPaise)}',
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xFFDDF1E8),
                            fontSize: 8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 18),
          _sectionHeading(
            periodLabel == null
                ? 'Transaction history (${ledger.transactionCount} entries)'
                : 'Transactions in period ($periodLabel)',
          ),
          pw.SizedBox(height: 8),
          _transactionsTable(transactions),
          pw.SizedBox(height: 12),
          _totalsRow(
            periodLabel == null ? ledger.totalSentPaise : periodSent,
            periodLabel == null ? ledger.totalReceivedPaise : periodReceived,
          ),
          pw.SizedBox(height: 10),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Closing balance: ${ledger.status.label} '
              '${Money.format(ledger.outstandingPaise.abs())}',
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10,
                color: ledger.outstandingPaise >= 0 ? _receive : _send,
              ),
            ),
          ),
        ],
      ),
    );
    return document.save();
  }

  // ------------------------------------------------------------------ pieces

  static pw.Widget _pageHeader(pw.Context context, String label) {
    return pw.Container(
      padding: const pw.EdgeInsets.only(bottom: 10),
      margin: const pw.EdgeInsets.only(bottom: 14),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Row(
            children: [
              pw.Container(
                width: 26,
                height: 26,
                alignment: pw.Alignment.center,
                decoration: pw.BoxDecoration(
                  color: _emerald,
                  borderRadius: pw.BorderRadius.circular(7),
                ),
                child: pw.Text(
                  'N',
                  style: pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'NAMU',
                    style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      letterSpacing: 1.5,
                      color: _ink,
                    ),
                  ),
                  pw.Text(
                    'Personal & business ledger',
                    style: const pw.TextStyle(fontSize: 7, color: _muted),
                  ),
                ],
              ),
            ],
          ),
          pw.Text(
            label.toUpperCase(),
            style: pw.TextStyle(
              fontSize: 7.5,
              letterSpacing: 1,
              color: _muted,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _pageFooter(pw.Context context) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _line, width: 0.8)),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'Generated offline by NAMU. Amounts in Indian Rupees (₹).',
            style: const pw.TextStyle(fontSize: 7, color: _muted),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 7, color: _muted),
          ),
        ],
      ),
    );
  }

  static pw.Widget _titleBlock({
    required String title,
    required String subtitle,
    required String meta,
  }) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 22,
            fontWeight: pw.FontWeight.bold,
            color: _ink,
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          subtitle,
          style: const pw.TextStyle(fontSize: 10, color: _muted),
        ),
        pw.SizedBox(height: 3),
        pw.Text(meta, style: const pw.TextStyle(fontSize: 8, color: _muted)),
      ],
    );
  }

  static pw.Widget _sectionHeading(String text) {
    return pw.Row(
      children: [
        pw.Container(width: 3, height: 13, color: _gold),
        pw.SizedBox(width: 7),
        pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: 11,
            fontWeight: pw.FontWeight.bold,
            color: _ink,
          ),
        ),
      ],
    );
  }

  static pw.Widget _summaryGrid(List<_SummaryCell> cells) {
    return pw.Row(
      children: [
        for (var i = 0; i < cells.length; i++) ...[
          if (i > 0) pw.SizedBox(width: 8),
          pw.Expanded(
            child: pw.Container(
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: _surface,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: _line),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    cells[i].label.toUpperCase(),
                    style: const pw.TextStyle(
                      fontSize: 6.5,
                      letterSpacing: 0.4,
                      color: _muted,
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    cells[i].value,
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: cells[i].color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  static pw.Widget _outstandingBox(
    String label,
    String amount,
    int entityCount,
    PdfColor color,
  ) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: _surface,
        borderRadius: pw.BorderRadius.circular(8),
        border: pw.Border.all(color: _line),
      ),
      child: pw.Row(
        children: [
          pw.Container(
            width: 7,
            height: 32,
            decoration: pw.BoxDecoration(
              color: color,
              borderRadius: pw.BorderRadius.circular(4),
            ),
          ),
          pw.SizedBox(width: 9),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                label,
                style: const pw.TextStyle(fontSize: 8, color: _muted),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                amount,
                style: pw.TextStyle(
                  fontSize: 13,
                  fontWeight: pw.FontWeight.bold,
                  color: color,
                ),
              ),
              pw.Text(
                '$entityCount ${entityCount == 1 ? 'entity' : 'entities'}',
                style: const pw.TextStyle(fontSize: 7, color: _muted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _transactionsTable(List<LedgerTransaction> transactions) {
    if (transactions.isEmpty) {
      return pw.Container(
        width: double.infinity,
        padding: const pw.EdgeInsets.all(14),
        decoration: pw.BoxDecoration(
          color: _surface,
          borderRadius: pw.BorderRadius.circular(8),
          border: pw.Border.all(color: _line),
        ),
        child: pw.Text(
          'No transactions in this period.',
          style: const pw.TextStyle(fontSize: 9, color: _muted),
        ),
      );
    }
    final rows = transactions
        .map(
          (t) => [
            AppDate.displayDate(t.date),
            t.time,
            t.entityName,
            t.type.label,
            t.obligationLabel,
            t.paymentModeLabel,
            t.currencyCode,
            Money.format(t.amountPaise),
          ],
        )
        .toList();
    return pw.TableHelper.fromTextArray(
      headers: const [
        'Date',
        'Time',
        'Entity',
        'Type',
        'Obligation',
        'Mode',
        'Ccy',
        'Amount (INR)',
      ],
      data: rows,
      border: pw.TableBorder.all(color: _line, width: 0.5),
      headerDecoration: const pw.BoxDecoration(color: _emerald),
      headerStyle: pw.TextStyle(
        color: PdfColors.white,
        fontSize: 7.5,
        fontWeight: pw.FontWeight.bold,
      ),
      headerAlignment: pw.Alignment.centerLeft,
      cellStyle: const pw.TextStyle(fontSize: 7.5, color: _ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      cellAlignments: {
        0: pw.Alignment.centerLeft,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerLeft,
        3: pw.Alignment.centerLeft,
        4: pw.Alignment.centerLeft,
        5: pw.Alignment.centerLeft,
        6: pw.Alignment.centerLeft,
        7: pw.Alignment.centerRight,
      },
      columnWidths: {
        0: const pw.FlexColumnWidth(1.1),
        1: const pw.FlexColumnWidth(0.7),
        2: const pw.FlexColumnWidth(1.9),
        3: const pw.FlexColumnWidth(0.8),
        4: const pw.FlexColumnWidth(1.3),
        5: const pw.FlexColumnWidth(1.0),
        6: const pw.FlexColumnWidth(0.6),
        7: const pw.FlexColumnWidth(1.3),
      },
      oddRowDecoration: const pw.BoxDecoration(color: _surface),
    );
  }

  static pw.Widget _totalsRow(int sent, int received) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: pw.BoxDecoration(
        color: _emeraldDark,
        borderRadius: pw.BorderRadius.circular(7),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'TOTAL SENT',
            style: const pw.TextStyle(
              fontSize: 7.5,
              letterSpacing: 0.5,
              color: PdfColor.fromInt(0xFFDDF1E8),
            ),
          ),
          pw.Text(
            Money.format(sent),
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
          ),
          pw.SizedBox(width: 22),
          pw.Text(
            'TOTAL RECEIVED',
            style: const pw.TextStyle(
              fontSize: 7.5,
              letterSpacing: 0.5,
              color: PdfColor.fromInt(0xFFDDF1E8),
            ),
          ),
          pw.Text(
            Money.format(received),
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.white,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _outstandingTable(List<EntityLedger> ledgers) {
    final rows = ledgers
        .where(
          (ledger) =>
              ledger.outstandingPaise != 0 ||
              ledger.recoverablePrincipalOutstandingPaise > 0 ||
              ledger.payableOutstandingPaise > 0,
        )
        .map(
          (ledger) => [
            ledger.entity.displayName,
            ledger.entity.type.label,
            Money.format(ledger.recoverablePrincipalOutstandingPaise),
            Money.format(ledger.payableOutstandingPaise),
            Money.format(ledger.outstandingPaise.abs()),
            ledger.status.label,
          ],
        )
        .toList();
    return pw.TableHelper.fromTextArray(
      headers: const [
        'Entity',
        'Type',
        'Receivable',
        'Payable',
        'Net',
        'Status',
      ],
      data: rows,
      border: pw.TableBorder.all(color: _line, width: 0.5),
      headerDecoration: const pw.BoxDecoration(color: _surface),
      headerStyle: pw.TextStyle(
        fontSize: 7.5,
        fontWeight: pw.FontWeight.bold,
        color: _ink,
      ),
      cellStyle: const pw.TextStyle(fontSize: 7.5, color: _ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      oddRowDecoration: const pw.BoxDecoration(color: _surface),
    );
  }

  static pw.Widget _paymentModeTable(List<PaymentModeReportStats> modes) {
    final rows = modes
        .map(
          (mode) => [
            mode.label,
            Money.count(mode.count),
            Money.format(mode.sentPaise),
            Money.format(mode.receivedPaise),
            Money.format(mode.totalPaise),
          ],
        )
        .toList();
    return pw.TableHelper.fromTextArray(
      headers: const ['Mode', 'Count', 'Sent', 'Received', 'Total'],
      data: rows,
      border: pw.TableBorder.all(color: _line, width: 0.5),
      headerDecoration: const pw.BoxDecoration(color: _surface),
      headerStyle: pw.TextStyle(
        fontSize: 7.5,
        fontWeight: pw.FontWeight.bold,
        color: _ink,
      ),
      cellStyle: const pw.TextStyle(fontSize: 7.5, color: _ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      oddRowDecoration: const pw.BoxDecoration(color: _surface),
    );
  }

  static pw.Widget _kv(String key, String value) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 3),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 42,
            child: pw.Text(
              key,
              style: const pw.TextStyle(fontSize: 7.5, color: _muted),
            ),
          ),
          pw.Expanded(
            child: pw.Text(
              value,
              style: const pw.TextStyle(fontSize: 8, color: _ink),
            ),
          ),
        ],
      ),
    );
  }

  static String _dateTime(DateTime value) {
    final time = AppDate.displayTime(
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}',
    );
    return '${AppDate.displayDate(value)} · $time';
  }
}

class _SummaryCell {
  const _SummaryCell(this.label, this.value, this.color);

  final String label;
  final String value;
  final PdfColor color;
}
