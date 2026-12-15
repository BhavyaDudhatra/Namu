import '../../features/entities/data/entity_repository.dart';
import '../../features/transactions/data/organization_repository.dart';
import '../../features/transactions/data/payment_mode_repository.dart';
import '../../features/transactions/data/transaction_repository.dart';
import 'csv_service.dart';
import 'excel_import_service.dart';

/// Imports a NAMU transactions CSV through exactly the same validated row
/// importer as Excel workbooks (duplicate skipping, obligation flags and
/// due dates included).
class CsvImportService {
  CsvImportService(
    this._entities,
    this._transactions, [
    this._organization,
    this._paymentModes,
  ]);

  final EntityRepository _entities;
  final TransactionRepository _transactions;
  final OrganizationRepository? _organization;
  final PaymentModeRepository? _paymentModes;

  Future<ExcelImportResult> importText(String text) async {
    final rows = CsvService.parseCsv(text);
    final importer = ExcelImportService(
      _entities,
      _transactions,
      _organization,
      _paymentModes,
    );
    return importer.importRows(rows);
  }
}
