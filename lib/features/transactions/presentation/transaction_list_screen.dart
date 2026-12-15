import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/ledger_tiles.dart';
import '../../settings/presentation/settings_screen.dart';
import 'transaction_detail_screen.dart';
import 'templates_screen.dart';
import 'transaction_filter_sheet.dart';
import 'transaction_form_screen.dart';

class TransactionListScreen extends ConsumerStatefulWidget {
  const TransactionListScreen({super.key});

  @override
  ConsumerState<TransactionListScreen> createState() =>
      _TransactionListScreenState();
}

class _TransactionListScreenState extends ConsumerState<TransactionListScreen> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<TransactionFilter>(transactionFilterProvider, (previous, next) {
      if (next.query != _search.text) {
        _search.value = TextEditingValue(
          text: next.query,
          selection: TextSelection.collapsed(offset: next.query.length),
        );
      }
    });

    final filter = ref.watch(transactionFilterProvider);
    final transactions = ref.watch(filteredTransactionsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transactions'),
        actions: [
          Stack(
            alignment: Alignment.topRight,
            children: [
              IconButton(
                tooltip: 'Filter transactions',
                onPressed: () => showTransactionFilterSheet(context, ref),
                icon: const Icon(Icons.tune_rounded),
              ),
              if (filter.activeCount > 0)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    constraints: const BoxConstraints(minWidth: 15),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${filter.activeCount}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            tooltip: 'Transaction templates',
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const TemplatesScreen())),
            icon: const Icon(Icons.bookmark_border_rounded),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add entry'),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onChanged: (value) => ref
                    .read(transactionFilterProvider.notifier)
                    .patch((filter) => filter.copyWith(query: value)),
                decoration: InputDecoration(
                  hintText: 'Search entity, notes or location',
                  prefixIcon: const Icon(Icons.search_rounded, size: 21),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            ref
                                .read(transactionFilterProvider.notifier)
                                .patch((filter) => filter.copyWith(query: ''));
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                ),
              ),
            ),
            _ActiveFilters(filter: filter),
            Expanded(
              child: AsyncView<List<LedgerTransaction>>(
                value: transactions,
                onRetry: () => ref.invalidate(filteredTransactionsProvider),
                data: (data) => RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(filteredTransactionsProvider);
                    await ref.read(filteredTransactionsProvider.future);
                  },
                  child: ListView(
                    padding: pagePadding(context),
                    children: [
                      _TotalsStrip(transactions: data),
                      const SizedBox(height: 4),
                      if (data.isEmpty)
                        _emptyState(context, filter)
                      else
                        ..._buildGroups(context, data),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(BuildContext context, TransactionFilter filter) {
    if (filter.hasAnyFilter) {
      return EmptyState(
        icon: Icons.filter_alt_off_rounded,
        title: 'No matching transactions',
        message:
            'Nothing matches the current search and filters. Try widening the '
            'date range or clearing filters.',
        actionLabel: 'Clear filters',
        onAction: () {
          _search.clear();
          ref.read(transactionFilterProvider.notifier).clearAll();
        },
      );
    }
    return EmptyState(
      icon: Icons.swap_horiz_rounded,
      title: 'No transactions yet',
      message:
          'Record money you send or receive and every balance updates '
          'automatically.',
      actionLabel: 'Add your first entry',
      onAction: () => _openForm(),
    );
  }

  List<Widget> _buildGroups(
    BuildContext context,
    List<LedgerTransaction> transactions,
  ) {
    final groups = <String, List<LedgerTransaction>>{};
    for (final transaction in transactions) {
      groups
          .putIfAbsent(
            AppDate.dayHeader(transaction.date),
            () => <LedgerTransaction>[],
          )
          .add(transaction);
    }
    final widgets = <Widget>[];
    for (final entry in groups.entries) {
      final net = entry.value.fold<int>(
        0,
        (sum, item) => sum + item.cashflowPaise,
      );
      widgets
        ..add(
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
            child: Row(
              children: [
                Text(
                  entry.key,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.muted(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  Money.format(net, showSign: true),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: net >= 0
                        ? AppColors.positive(context)
                        : AppColors.negative(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        )
        ..add(
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              children: [
                for (var i = 0; i < entry.value.length; i++) ...[
                  TransactionTile(
                    transaction: entry.value[i],
                    onTap: () => _openDetail(entry.value[i]),
                  ),
                  if (i < entry.value.length - 1)
                    Divider(
                      height: 1,
                      indent: 68,
                      color: AppColors.lineColor(context),
                    ),
                ],
              ],
            ),
          ),
        );
    }
    return widgets;
  }

  Future<void> _openForm() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const TransactionFormScreen()));
  }

  void _openDetail(LedgerTransaction transaction) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(transactionId: transaction.id),
      ),
    );
  }
}

class _ActiveFilters extends ConsumerWidget {
  const _ActiveFilters({required this.filter});

  final TransactionFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chips = <Widget>[];
    final notifier = ref.read(transactionFilterProvider.notifier);
    final categoryName = ref
        .watch(categoriesProvider)
        .value
        ?.where((item) => item.id == filter.categoryId)
        .map((item) => item.displayName)
        .firstOrNull;
    final tagName = ref
        .watch(tagsProvider)
        .value
        ?.where((item) => item.id == filter.tagId)
        .map((item) => item.displayName)
        .firstOrNull;

    void add(
      String label,
      TransactionFilter Function(TransactionFilter) update,
    ) {
      chips.add(
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: InputChip(
            label: Text(label),
            visualDensity: VisualDensity.compact,
            onDeleted: () => notifier.patch(update),
          ),
        ),
      );
    }

    if (filter.transactionType != null) {
      add(
        filter.transactionType!.label,
        (value) => value.copyWith(transactionType: null),
      );
    }
    if (filter.entityType != null) {
      add(
        filter.entityType!.pluralLabel,
        (value) => value.copyWith(entityType: null),
      );
    }
    final modeKey = filter.paymentModeKey ?? filter.paymentMode?.name;
    if (modeKey != null && modeKey.isNotEmpty) {
      add(
        paymentModeLabelFromKey(modeKey),
        (value) => value.copyWith(paymentMode: null, paymentModeKey: null),
      );
    }
    if (filter.categoryId != null) {
      add(
        categoryName ?? 'Category',
        (value) => value.copyWith(categoryId: null),
      );
    }
    if (filter.tagId != null) {
      add(tagName ?? 'Tag', (value) => value.copyWith(tagId: null));
    }
    if (filter.dateFrom != null || filter.dateTo != null) {
      add(
        '${filter.dateFrom == null ? 'Any' : AppDate.displayDate(filter.dateFrom!)}'
        ' – '
        '${filter.dateTo == null ? 'Today' : AppDate.displayDate(filter.dateTo!)}',
        (value) => value.copyWith(dateFrom: null, dateTo: null),
      );
    }
    if (filter.minAmountPaise != null || filter.maxAmountPaise != null) {
      add(
        '₹ ${filter.minAmountPaise == null ? '0' : Money.formatPlain(filter.minAmountPaise!)}'
        ' – '
        '${filter.maxAmountPaise == null ? 'Any' : Money.formatPlain(filter.maxAmountPaise!)}',
        (value) => value.copyWith(minAmountPaise: null, maxAmountPaise: null),
      );
    }

    if (chips.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          ...chips,
          TextButton.icon(
            onPressed: notifier.clearAll,
            icon: const Icon(Icons.clear_all_rounded, size: 17),
            label: const Text('Clear'),
          ),
        ],
      ),
    );
  }
}

class _TotalsStrip extends StatelessWidget {
  const _TotalsStrip({required this.transactions});

  final List<LedgerTransaction> transactions;

  @override
  Widget build(BuildContext context) {
    var sent = 0;
    var received = 0;
    for (final transaction in transactions) {
      if (transaction.isSend) {
        sent += transaction.amountPaise;
      } else {
        received += transaction.amountPaise;
      }
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: _StripValue(
              label: 'Sent',
              value: sent,
              color: AppColors.negative(context),
              icon: Icons.north_east_rounded,
            ),
          ),
          Container(width: 1, height: 32, color: AppColors.lineColor(context)),
          const SizedBox(width: 14),
          Expanded(
            child: _StripValue(
              label: 'Received',
              value: received,
              color: AppColors.positive(context),
              icon: Icons.south_west_rounded,
            ),
          ),
          Container(width: 1, height: 32, color: AppColors.lineColor(context)),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Entries',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
              const SizedBox(height: 2),
              Text(
                Money.count(transactions.length),
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StripValue extends StatelessWidget {
  const _StripValue({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  final String label;
  final int value;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Money.format(value),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700, color: color),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
