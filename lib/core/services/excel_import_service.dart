import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';

import '../../shared/models/enums.dart';
import '../../shared/models/filters.dart';
import '../../shared/models/ledger_entity.dart';
import '../../shared/models/ledger_transaction.dart';
import '../../features/entities/data/entity_repository.dart';
import '../../features/transactions/data/organization_repository.dart';
import '../../features/transactions/data/payment_mode_repository.dart';
import '../../features/transactions/data/transaction_repository.dart';
import 'finance_service.dart';
import '../utils/app_date.dart';
import '../utils/money.dart';

class ExcelImportResult {
  const ExcelImportResult({
    required this.imported,
    required this.skippedDuplicates,
    required this.failed,
    required this.messages,
  });

  final int imported;
  final int skippedDuplicates;
  final int failed;
  final List<String> messages;

  String get summary =>
      '$imported transaction${imported == 1 ? '' : 's'} imported · '
      '$skippedDuplicates duplicate${skippedDuplicates == 1 ? '' : 's'} skipped · '
      '$failed row${failed == 1 ? '' : 's'} failed';
}

/// Imports the transaction sheet produced by NAMU's Excel export.
///
/// The importer never invents financial values: every row must contain an
/// entity name, a valid type, a positive amount and a real date. Duplicates
/// (same entity, type, amount, date, time, description, location) are skipped
/// so importing the same file twice is safe.
class ExcelImportService {
  ExcelImportService(
    this._entities,
    this._transactions, [
    this._organization,
    this._paymentModes,
  ]);

  final EntityRepository _entities;
  final TransactionRepository _transactions;
  final OrganizationRepository? _organization;
  final PaymentModeRepository? _paymentModes;

  Future<ExcelImportResult> import(Uint8List bytes) async {
    final Excel excel;
    try {
      excel = Excel.decodeBytes(bytes);
    } catch (error) {
      throw const FormatException('This is not a valid Excel workbook.');
    }

    final sheet = _chooseSheet(excel);
    if (sheet == null) {
      throw const FormatException(
        'The workbook does not contain a transactions sheet.',
      );
    }

    final rows = sheet.rows.map((row) => row.map(_cellText).toList()).toList();
    return importRows(rows);
  }

  /// Shared row importer used by both Excel workbooks and CSV files.
  Future<ExcelImportResult> importRows(List<List<String>> rows) async {
    final headerInfo = _findHeader(rows);
    if (headerInfo == null) {
      throw const FormatException(
        'Could not find the expected transaction columns in the first sheet.',
      );
    }

    final map = headerInfo.columns;
    final required = ['entity name', 'transaction type', 'amount'];
    for (final column in required) {
      if (!map.containsKey(column)) {
        throw FormatException('The workbook is missing the "$column" column.');
      }
    }
    if (!map.containsKey('date')) {
      throw const FormatException('The workbook is missing the "Date" column.');
    }

    final importedKeys = <int, Set<String>>{};
    var imported = 0;
    var duplicates = 0;
    var failed = 0;
    final messages = <String>[];

    for (var index = headerInfo.headerRow + 1; index < rows.length; index++) {
      final row = rows[index];
      if (row.every((value) => value.trim().isEmpty)) continue;
      final rowNumber = index + 1;
      try {
        final entityName = _value(row, map['entity name']).trim();
        if (entityName.isEmpty) {
          failed++;
          messages.add('Row $rowNumber: entity name is empty.');
          continue;
        }
        final entityType = _parseEntityType(_value(row, map['entity type']));
        final transactionType = _parseTransactionType(
          _value(row, map['transaction type']),
        );

        final recoverableRaw = _value(row, map['will get back']);
        final needToRepayRaw = _value(row, map['need to repay']);
        final obligationRaw = _value(row, map['obligation']);
        final isRecoverable = transactionType == TransactionType.send
            ? _parseObligationFlag(
                recoverableRaw,
                obligationRaw,
                'recoverable',
                fallback: true,
              )
            : true;
        final isRepayable = transactionType == TransactionType.receive
            ? _parseObligationFlag(
                needToRepayRaw,
                obligationRaw,
                'repayable',
                fallback: false,
              )
            : false;
        final currencyRaw = _value(row, map['currency']).trim().toUpperCase();
        final currencyCode = currencyRaw.isEmpty ? 'INR' : currencyRaw;
        int? originalAmountMinor;
        int? currencyRateMicro;
        if (currencyCode != 'INR') {
          final originalMajor = double.tryParse(
            _value(row, map['original amount']).replaceAll(',', '').trim(),
          );
          final inrPerMajor = double.tryParse(
            _value(row, map['exchange rate']).replaceAll(',', '').trim(),
          );
          if (originalMajor == null || inrPerMajor == null) {
            throw const FormatException(
              'Original amount and exchange rate are required for foreign currency rows.',
            );
          }
          originalAmountMinor = FinanceService.instance.toMinorUnits(
            originalMajor,
            currencyCode,
          );
          var minorFactor = 1;
          for (
            var i = 0;
            i < FinanceService.minorUnitExponent(currencyCode);
            i++
          ) {
            minorFactor *= 10;
          }
          currencyRateMicro = (inrPerMajor * 100 / minorFactor * 1000000)
              .round();
        }
        final amountPaise = _parseAmount(_value(row, map['amount']));
        if (amountPaise == null || amountPaise <= 0) {
          failed++;
          messages.add('Row $rowNumber: amount is not valid.');
          continue;
        }
        final date = _parseDate(_value(row, map['date']));
        if (date == null) {
          failed++;
          messages.add('Row $rowNumber: date is not valid.');
          continue;
        }
        final time = _parseTime(_value(row, map['time']));
        if (time == null) {
          failed++;
          messages.add('Row $rowNumber: time is not valid.');
          continue;
        }
        final dueDate = _parseDate(_value(row, map['due date']));
        final expectedIndex =
            map['expected return repayment'] ??
            map['expected return repayment date'] ??
            map['expected return'] ??
            map['expected repayment'];
        final expectedReturnDate = _parseDate(_value(row, expectedIndex));
        final modeRaw = _value(row, map['payment mode']).trim();
        final modeKey = await _resolveModeKey(modeRaw);
        final description = _value(row, map['description']).trim();
        final location = _value(row, map['location']).trim();

        int? categoryId;
        final categoryName = _value(row, map['category']).trim();
        if (categoryName.isNotEmpty && categoryName != 'Uncategorized') {
          categoryId = await _organization?.findOrCreateCategory(categoryName);
        }
        final tagIds = <int>[];
        for (final tagName in _value(row, map['tags']).split(',')) {
          final clean = tagName.trim();
          if (clean.isEmpty || clean == 'No tags') continue;
          final id = await _organization?.findOrCreateTag(clean);
          if (id != null) tagIds.add(id);
        }

        var ledger = await _entities.findByNameAndType(entityName, entityType);
        if (ledger == null) {
          final now = DateTime.now();
          final id = await _entities.create(
            LedgerEntity(
              type: entityType,
              name: entityName,
              createdAt: now,
              updatedAt: now,
            ),
          );
          ledger = await _entities.getLedger(id);
        }
        if (ledger == null) {
          failed++;
          messages.add('Row $rowNumber: entity could not be created.');
          continue;
        }
        if (ledger.entity.isArchived) {
          await _entities.setArchived(ledger.entity.id!, false);
          ledger = await _entities.getLedger(ledger.entity.id!);
        }
        final entityId = ledger!.entity.id!;

        final key = [
          entityId,
          transactionType.name,
          amountPaise,
          AppDate.isoDate(date),
          time,
          description,
          location,
          isRecoverable ? 1 : 0,
          isRepayable ? 1 : 0,
          currencyCode,
          originalAmountMinor ?? '',
          currencyRateMicro ?? '',
          dueDate == null ? '' : AppDate.isoDate(dueDate),
          expectedReturnDate == null ? '' : AppDate.isoDate(expectedReturnDate),
        ].join('|');

        final existing =
            importedKeys[entityId] ?? await _existingKeys(entityId);
        importedKeys[entityId] = existing;
        if (existing.contains(key)) {
          duplicates++;
          continue;
        }

        await _transactions.create(
          entityId: entityId,
          type: transactionType,
          amountPaise: amountPaise,
          paymentModeKey: modeKey,
          date: date,
          time: time,
          description: description.isEmpty ? null : description,
          location: location.isEmpty ? null : location,
          isRecoverable: isRecoverable,
          isRepayable: isRepayable,
          currencyCode: currencyCode,
          originalAmountMinor: originalAmountMinor,
          currencyRateMicro: currencyRateMicro,
          dueDate: dueDate,
          expectedReturnDate: expectedReturnDate,
          categoryId: categoryId,
          tagIds: tagIds,
        );
        existing.add(key);
        imported++;
      } catch (error) {
        failed++;
        messages.add('Row $rowNumber: ${_friendlyError(error)}');
        debugPrint('Excel import row $rowNumber failed: $error');
      }
    }

    return ExcelImportResult(
      imported: imported,
      skippedDuplicates: duplicates,
      failed: failed,
      messages: messages,
    );
  }

  Sheet? _chooseSheet(Excel excel) {
    for (final name in [
      'All Transactions',
      'Transactions',
      'Transaction History',
    ]) {
      if (excel.tables.containsKey(name)) {
        final sheet = excel.tables[name];
        if (sheet != null) return sheet;
      }
    }
    if (excel.tables.isEmpty) return null;
    return excel.tables.values.first;
  }

  _HeaderInfo? _findHeader(List<List<String>> rows) {
    for (
      var rowIndex = 0;
      rowIndex < rows.length && rowIndex < 12;
      rowIndex++
    ) {
      final row = rows[rowIndex];
      final columns = <String, int>{};
      for (var column = 0; column < row.length; column++) {
        final key = _normalize(row[column]);
        if (key.isNotEmpty && !columns.containsKey(key)) {
          columns[key] = column;
        }
      }
      if (columns.containsKey('entity name') &&
          columns.containsKey('transaction type')) {
        return _HeaderInfo(headerRow: rowIndex, columns: columns);
      }
    }
    return null;
  }

  Future<Set<String>> _existingKeys(int entityId) async {
    final transactions = await _transactions.forEntity(
      entityId,
      sort: TransactionSort.oldest,
    );
    return transactions.map(_keyForTransaction).toSet();
  }

  String _keyForTransaction(LedgerTransaction transaction) {
    return [
      transaction.entityId,
      transaction.type.name,
      transaction.amountPaise,
      AppDate.isoDate(transaction.date),
      transaction.time,
      transaction.description ?? '',
      transaction.location ?? '',
      transaction.isRecoverable ? 1 : 0,
      transaction.isRepayable ? 1 : 0,
      transaction.currencyCode,
      transaction.originalAmountMinor ?? '',
      transaction.currencyRateMicro ?? '',
      transaction.dueDate == null ? '' : AppDate.isoDate(transaction.dueDate!),
      transaction.expectedReturnDate == null
          ? ''
          : AppDate.isoDate(transaction.expectedReturnDate!),
    ].join('|');
  }

  static bool _parseObligationFlag(
    String primary,
    String secondary,
    String positive, {
    required bool fallback,
  }) {
    final value = primary.trim().toLowerCase().replaceAll('-', ' ');
    if (value == 'no' ||
        value == 'false' ||
        value == '0' ||
        value == 'n' ||
        value == 'non $positive') {
      return false;
    }
    if (value == 'yes' ||
        value == 'true' ||
        value == '1' ||
        value == 'y' ||
        value == positive) {
      return true;
    }
    final other = secondary.trim().toLowerCase().replaceAll('-', ' ');
    if (other.contains('non $positive')) return false;
    if (other.contains(positive)) return true;
    return fallback;
  }

  String _value(List<String> row, int? index) {
    if (index == null || index < 0 || index >= row.length) return '';
    return row[index];
  }

  static String _cellText(Data? data) {
    final value = data?.value;
    if (value == null) return '';
    if (value is DateCellValue) {
      return AppDate.isoDate(value.asDateTimeLocal());
    }
    if (value is TextCellValue) {
      return value.value.toString().trim();
    }
    return value.toString().trim();
  }

  static String _normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll('₹', '')
        .replaceAll(RegExp(r'\(.*?\)'), '')
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static EntityType _parseEntityType(String value) {
    final normalized = value.toLowerCase().trim();
    if (normalized.contains('business') ||
        normalized.contains('company') ||
        normalized.contains('shop')) {
      return EntityType.business;
    }
    return EntityType.person;
  }

  static TransactionType _parseTransactionType(String value) {
    final normalized = value.toLowerCase().trim();
    if (normalized.contains('receive') ||
        normalized.contains('credit') ||
        normalized.contains('incoming') ||
        normalized.contains('money in')) {
      return TransactionType.receive;
    }
    return TransactionType.send;
  }

  Future<String> _resolveModeKey(String value) async {
    final normalized = value.trim();
    if (normalized.isEmpty) return PaymentMode.other.name;
    for (final mode in PaymentMode.values) {
      if (mode.name.toLowerCase() == normalized.toLowerCase() ||
          mode.label.toLowerCase() == normalized.toLowerCase()) {
        return mode.name;
      }
    }
    final lower = normalized.toLowerCase();
    if (lower.contains('upi') || lower.contains('gpay')) {
      return PaymentMode.upi.name;
    }
    if (lower.contains('bank') || lower.contains('neft')) {
      return PaymentMode.bankTransfer.name;
    }
    if (lower.contains('debit')) return PaymentMode.debitCard.name;
    if (lower.contains('credit')) return PaymentMode.creditCard.name;
    if (lower.contains('cheque') || lower.contains('check')) {
      return PaymentMode.cheque.name;
    }
    if (lower.contains('cash')) return PaymentMode.cash.name;
    final repo = _paymentModes;
    if (repo != null) return repo.resolveOrCreate(normalized);
    return normalized;
  }

  static int? _parseAmount(String value) {
    final cleaned = value
        .replaceAll('₹', '')
        .replaceAll(',', '')
        .replaceAll(' ', '')
        .trim();
    if (cleaned.isEmpty) return null;
    final numeric = double.tryParse(cleaned);
    if (numeric != null) {
      if (numeric <= 0) return null;
      return (numeric * 100).round();
    }
    return Money.parseToPaise(cleaned);
  }

  static DateTime? _parseDate(String value) {
    final text = value.trim();
    if (text.isEmpty) return null;
    // NAMU exports use DD-MM-YYYY. That must be tried before the ISO parser,
    // which would otherwise read "01-04-2025" as year 1, month 4, day 2025.
    final match = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})$')
        .firstMatch(text);
    if (match != null) {
      final day = int.tryParse(match.group(1)!);
      final month = int.tryParse(match.group(2)!);
      var year = int.tryParse(match.group(3)!);
      if (day == null || month == null || year == null) return null;
      if (year < 100) year += 2000;
      final date = DateTime(year, month, day);
      if (date.year == year && date.month == month && date.day == day) {
        return date;
      }
      return null;
    }
    return AppDate.parseIsoDate(text) ?? DateTime.tryParse(text);
  }

  static String? _parseTime(String value) {
    final text = value.trim();
    if (text.isEmpty) return '00:00';
    final match = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2})?\s*([AaPp][Mm])?$')
        .firstMatch(text);
    if (match == null) return null;
    var hour = int.tryParse(match.group(1)!);
    final minute = int.tryParse(match.group(2)!);
    if (hour == null ||
        minute == null ||
        minute < 0 ||
        minute > 59 ||
        hour < 0 ||
        hour > 23) {
      return null;
    }
    final meridiem = match.group(3)?.toLowerCase();
    if (meridiem != null) {
      if (hour < 1 || hour > 12) return null;
      if (meridiem == 'pm' && hour != 12) hour += 12;
      if (meridiem == 'am' && hour == 12) hour = 0;
    }
    return '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
  }

  static String _friendlyError(Object error) {
    if (error is FormatException) return error.message;
    return error.toString();
  }
}

class _HeaderInfo {
  const _HeaderInfo({required this.headerRow, required this.columns});

  final int headerRow;
  final Map<String, int> columns;
}
