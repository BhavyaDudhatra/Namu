import 'finance_service.dart';
import '../../shared/models/enums.dart';
import '../../shared/models/ledger_transaction.dart';
import '../utils/app_date.dart';

/// Minimal, dependency-free CSV reader/writer for transaction files.
///
/// The writer mirrors the Excel transactions sheet (same headers, amounts as
/// decimal rupees, DD-MM-YYYY dates) so a CSV export imports back through the
/// same row importer as the Excel workbook.
class CsvService {
  CsvService._();

  static String transactionsToCsv(List<LedgerTransaction> transactions) {
    final rows = <List<Object?>>[
      const [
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
      ],
      for (final t in transactions)
        [
          t.reference,
          t.entityName,
          t.entityType.label,
          t.type.label,
          (t.amountPaise / 100).toStringAsFixed(2),
          t.currencyCode,
          t.originalAmountMinor == null
              ? ''
              : (t.originalAmountMinor! / _minorFactor(t.currencyCode))
                    .toStringAsFixed(
                      FinanceService.minorUnitExponent(t.currencyCode),
                    ),
          _exchangeRate(t),
          t.paymentModeLabel,
          t.dateLabel,
          t.time,
          t.description ?? '',
          t.location ?? '',
          t.isSend ? (t.isRecoverable ? 'Yes' : 'No') : '',
          t.obligationLabel,
          t.isSend ? '' : (t.isRepayable ? 'Yes' : 'No'),
          t.dueDate == null ? '' : AppDate.displayDate(t.dueDate!),
          t.expectedReturnDate == null
              ? ''
              : AppDate.displayDate(t.expectedReturnDate!),
          t.categoryLabel,
          t.tags.isEmpty ? '' : t.tagsLabel,
        ],
    ];
    return buildCsv(rows);
  }

  static int _minorFactor(String code) {
    var factor = 1;
    for (var i = 0; i < FinanceService.minorUnitExponent(code); i++) {
      factor *= 10;
    }
    return factor;
  }

  static String _exchangeRate(LedgerTransaction t) {
    final rateMicro = t.currencyRateMicro;
    if (rateMicro == null || t.currencyCode == 'INR') return '';
    final inrPerMajor =
        rateMicro / 1000000 * _minorFactor(t.currencyCode) / 100;
    return inrPerMajor.toStringAsFixed(4);
  }

  static String buildCsv(List<List<Object?>> rows) {
    return rows
        .map(
          (row) =>
              row.map((cell) => escapeCell(cell?.toString() ?? '')).join(','),
        )
        .join('\r\n');
  }

  static String escapeCell(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  /// Parses CSV text handling quoted fields, doubled quotes and CRLF/LF
  /// line endings. A trailing newline does not produce a phantom row.
  static List<List<String>> parseCsv(String text) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var index = 0;

    void endField() {
      row.add(field.toString());
      field.clear();
    }

    void endRow() {
      endField();
      rows.add(row);
      row = <String>[];
    }

    while (index < text.length) {
      final char = text[index];
      if (inQuotes) {
        if (char == '"') {
          if (index + 1 < text.length && text[index + 1] == '"') {
            field.write('"');
            index += 2;
          } else {
            inQuotes = false;
            index++;
          }
        } else {
          field.write(char);
          index++;
        }
      } else if (char == '"' && field.isEmpty) {
        inQuotes = true;
        index++;
      } else if (char == ',') {
        endField();
        index++;
      } else if (char == '\r') {
        if (index + 1 < text.length && text[index + 1] == '\n') index++;
        endRow();
        index++;
      } else if (char == '\n') {
        endRow();
        index++;
      } else {
        field.write(char);
        index++;
      }
    }
    if (field.isNotEmpty || row.isNotEmpty) {
      endRow();
    }
    return rows;
  }
}
