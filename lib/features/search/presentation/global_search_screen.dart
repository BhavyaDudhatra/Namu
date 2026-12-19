import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/global_search.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/ledger_tiles.dart';
import '../../entities/presentation/entity_detail_screen.dart';
import '../../transactions/presentation/templates_screen.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';

/// One offline search across people/businesses, transactions and templates.
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setQuery(String value) => setState(() => _query = value);

  void _applySuggestion(String suggestion) {
    _search.text = suggestion;
    _search.selection = TextSelection.collapsed(offset: suggestion.length);
    _setQuery(suggestion);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim();
    final value = query.isEmpty ? null : ref.watch(globalSearchProvider(query));

    return Scaffold(
      appBar: AppBar(title: const Text('Search NAMU')),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _setQuery,
                decoration: InputDecoration(
                  hintText: 'Search people, notes, amounts, dates or templates',
                  prefixIcon: const Icon(Icons.search_rounded, size: 21),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            _setQuery('');
                          },
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                ),
              ),
            ),
            Expanded(
              child: query.isEmpty
                  ? _buildEmptyQuery()
                  : AsyncView<GlobalSearchResults>(
                      value: value!,
                      onRetry: () =>
                          ref.invalidate(globalSearchProvider(query)),
                      data: (results) => _buildResults(results, query),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyQuery() {
    const suggestions = [
      'Loan',
      'Rent',
      'UPI',
      'repayable',
      'borrowed payable',
    ];
    return ListView(
      padding: pagePadding(context),
      children: [
        const EmptyState(
          icon: Icons.search_rounded,
          title: 'Search everything, offline',
          message:
              'Find people and businesses by name, phone or email; entries by '
              'entity, notes, location, category, tags, payment mode, amount '
              'or DD-MM-YYYY date; and reusable templates.',
        ),
        const SizedBox(height: 18),
        Text('Try', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final suggestion in suggestions)
              ActionChip(
                label: Text(suggestion),
                onPressed: () => _applySuggestion(suggestion),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildResults(GlobalSearchResults results, String query) {
    if (results.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No results for "$query"',
        message:
            'Try a name, a few words from notes, an amount like 1000, or a '
            'date like 05-03-2025.',
      );
    }

    return ListView(
      padding: pagePadding(context),
      children: [
        if (results.entities.isNotEmpty) ...[
          SectionTitle(
            title: 'People & businesses',
            subtitle:
                '${results.entities.length} match${results.entities.length == 1 ? '' : 'es'}',
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              children: [
                for (var i = 0; i < results.entities.length; i++) ...[
                  EntityTile(
                    ledger: results.entities[i],
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => EntityDetailScreen(
                          entityId: results.entities[i].entity.id!,
                        ),
                      ),
                    ),
                  ),
                  if (i < results.entities.length - 1)
                    const Divider(height: 1, indent: 16),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (results.transactions.isNotEmpty) ...[
          SectionTitle(
            title: 'Transactions',
            subtitle:
                '${results.transactions.length} match${results.transactions.length == 1 ? '' : 'es'}',
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              children: [
                for (var i = 0; i < results.transactions.length; i++) ...[
                  TransactionTile(
                    transaction: results.transactions[i],
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TransactionDetailScreen(
                          transactionId: results.transactions[i].id,
                        ),
                      ),
                    ),
                  ),
                  if (i < results.transactions.length - 1)
                    const Divider(height: 1, indent: 16),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (results.templates.isNotEmpty) ...[
          SectionTitle(
            title: 'Templates',
            subtitle:
                '${results.templates.length} match${results.templates.length == 1 ? '' : 'es'}',
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              children: [
                for (var i = 0; i < results.templates.length; i++) ...[
                  ListTile(
                    leading: const Icon(Icons.bookmark_border_rounded),
                    title: Text(results.templates[i].name),
                    subtitle: Text(
                      '${results.templates[i].entityName} • '
                      '${results.templates[i].type.label} • '
                      '${Money.format(results.templates[i].amountPaise)}',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => TemplateDetailScreen(
                          templateId: results.templates[i].id!,
                        ),
                      ),
                    ),
                  ),
                  if (i < results.templates.length - 1)
                    const Divider(height: 1, indent: 16),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }
}
