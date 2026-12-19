import '../../../shared/models/filters.dart';
import '../../../shared/models/global_search.dart';
import '../../entities/data/entity_repository.dart';
import '../../transactions/data/template_repository.dart';
import '../../transactions/data/transaction_repository.dart';

/// One local search across entities, transactions and templates.
///
/// Everything is read from SQLite on the device; no network, index service or
/// cached copy is involved. Balances shown in hits are the same derived
/// ledgers used everywhere else.
class GlobalSearchRepository {
  GlobalSearchRepository(this._entities, this._transactions, this._templates);

  final EntityRepository _entities;
  final TransactionRepository _transactions;
  final TemplateRepository _templates;

  static const int entityLimit = 15;
  static const int transactionLimit = 25;
  static const int templateLimit = 10;

  Future<GlobalSearchResults> search(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return const GlobalSearchResults();

    final entities = await _entities.getLedgers(search: query);
    final transactions = await _transactions.query(
      TransactionFilter(query: query, sort: TransactionSort.newest),
      limit: transactionLimit,
    );
    final templates = await _templates.all(query: query);

    return GlobalSearchResults(
      entities: entities.take(entityLimit).toList(growable: false),
      transactions: transactions,
      templates: templates.take(templateLimit).toList(growable: false),
    );
  }
}
