import 'ledger_entity.dart';
import 'ledger_transaction.dart';
import 'transaction_template.dart';

/// Combined hits for one global search query. Each section is capped by the
/// repository so a broad query cannot build an unbounded result list.
class GlobalSearchResults {
  const GlobalSearchResults({
    this.entities = const [],
    this.transactions = const [],
    this.templates = const [],
  });

  final List<EntityLedger> entities;
  final List<LedgerTransaction> transactions;
  final List<TransactionTemplate> templates;

  int get totalCount =>
      entities.length + transactions.length + templates.length;

  bool get isEmpty => totalCount == 0;
}
