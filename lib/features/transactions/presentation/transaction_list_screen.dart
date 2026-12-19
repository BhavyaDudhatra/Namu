import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/attachment_service.dart';
import '../../../core/services/excel_export_service.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/export_sheet.dart';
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
  bool _selectionMode = false;
  bool _bulkBusy = false;
  final Set<int> _selectedIds = <int>{};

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
    final visible = transactions.value ?? const <LedgerTransaction>[];
    final strings = AppStrings.of(
      ref.watch(appSettingsProvider).value?.language,
    );
    final selectedVisible = visible
        .where((t) => _selectedIds.contains(t.id))
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectionMode
              ? '${selectedVisible.length} selected'
              : strings.transactions,
        ),
        actions: [
          if (_selectionMode) ...[
            IconButton(
              tooltip: 'Select all visible',
              onPressed: _bulkBusy
                  ? null
                  : () => setState(() {
                      _selectedIds
                        ..clear()
                        ..addAll(visible.map((t) => t.id));
                    }),
              icon: const Icon(Icons.select_all_rounded),
            ),
            IconButton(
              tooltip: 'Cancel selection',
              onPressed: _bulkBusy ? null : _exitSelection,
              icon: const Icon(Icons.close_rounded),
            ),
          ] else ...[
            IconButton(
              tooltip: 'Select entries',
              onPressed: () => setState(() => _selectionMode = true),
              icon: const Icon(Icons.checklist_rounded),
            ),
          ],
          if (!_selectionMode)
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
      floatingActionButton: _selectionMode
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded),
              label: Text(strings.addEntry),
            ),
      bottomNavigationBar: _selectionMode
          ? _BulkActionBar(
              selectedCount: selectedVisible.length,
              busy: _bulkBusy,
              onCategory: _bulkCategory,
              onTag: _bulkTag,
              onExport: _bulkExport,
              onDelete: _bulkDelete,
            )
          : null,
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
                  if (_selectionMode)
                    Row(
                      children: [
                        Checkbox(
                          value: _selectedIds.contains(entry.value[i].id),
                          onChanged: _bulkBusy
                              ? null
                              : (_) => _toggleSelected(entry.value[i].id),
                        ),
                        Expanded(
                          child: TransactionTile(
                            transaction: entry.value[i],
                            onTap: () => _toggleSelected(entry.value[i].id),
                          ),
                        ),
                      ],
                    )
                  else
                    GestureDetector(
                      onLongPress: () => _enterSelection(entry.value[i].id),
                      child: TransactionTile(
                        transaction: entry.value[i],
                        onTap: () => _openDetail(entry.value[i]),
                      ),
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

  List<LedgerTransaction> _selectedTransactions() {
    final visible =
        ref.read(filteredTransactionsProvider).value ??
        const <LedgerTransaction>[];
    return visible
        .where((t) => _selectedIds.contains(t.id))
        .toList(growable: false);
  }

  void _enterSelection(int id) {
    setState(() {
      _selectionMode = true;
      _selectedIds.add(id);
    });
  }

  void _toggleSelected(int id) {
    if (_bulkBusy) return;
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedIds.clear();
    });
  }

  Future<void> _bulkDelete() async {
    final selected = _selectedTransactions();
    if (selected.isEmpty || _bulkBusy) return;
    final total = selected.fold<int>(0, (sum, t) => sum + t.amountPaise);
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete ${selected.length} entries?',
      message:
          'This moves ${selected.length} '
          'entr${selected.length == 1 ? 'y' : 'ies'} totaling '
          '${Money.format(total)} to trash. Balances are recalculated; '
          'restore anytime from Settings > Trash.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed || !mounted) return;
    setState(() => _bulkBusy = true);
    try {
      final attachments = await ref
          .read(transactionRepositoryProvider)
          .deleteMany(selected.map((t) => t.id));
      for (final attachment in attachments) {
        await AttachmentService.instance.deleteFile(attachment.filePath);
      }
      ref.read(dataRevisionProvider.notifier).bump();
      _exitSelection();
      if (mounted) {
        showAppSnackBar(context, 'Deleted ${selected.length} entries.');
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not delete entries: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  Future<void> _bulkExport() async {
    final selected = _selectedTransactions();
    if (selected.isEmpty || _bulkBusy) return;
    final bytes = ExcelExportService.buildTransactionsWorkbook(
      transactions: selected,
      title: 'Selected transactions',
    );
    await showExportOptions(
      context,
      bytes: bytes,
      fileName: ExcelExportService.transactionsFileName('NAMU_selected'),
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      title: 'Selected transactions',
      subtitle: '${selected.length} entries will be exported to Excel.',
    );
  }

  Future<void> _bulkCategory() async {
    final selected = _selectedTransactions();
    if (selected.isEmpty || _bulkBusy) return;
    final categories = await ref.read(activeCategoriesProvider.future);
    if (!mounted) return;
    final picked = await showModalBottomSheet<int?>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Set category for selected')),
            ListTile(
              leading: const Icon(Icons.category_outlined),
              title: const Text('No category'),
              onTap: () => Navigator.pop(context, -1),
            ),
            for (final category in categories)
              ListTile(
                leading: const Icon(Icons.category_outlined),
                title: Text(category.displayName),
                onTap: () => Navigator.pop(context, category.id),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _bulkBusy = true);
    try {
      final count = await ref
          .read(transactionRepositoryProvider)
          .setCategoryMany(
            selected.map((t) => t.id),
            picked < 0 ? null : picked,
          );
      ref.read(dataRevisionProvider.notifier).bump();
      _exitSelection();
      if (mounted) {
        showAppSnackBar(context, 'Updated category on $count entries.');
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not update entries: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }

  Future<void> _bulkTag() async {
    final selected = _selectedTransactions();
    if (selected.isEmpty || _bulkBusy) return;
    final tags = await ref.read(tagsProvider.future);
    if (!mounted) return;
    if (tags.isEmpty) {
      showAppSnackBar(
        context,
        'No tags yet. Add one from Settings > Organization.',
        error: true,
      );
      return;
    }
    final picked = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Add tag to selected')),
            for (final tag in tags)
              ListTile(
                leading: const Icon(Icons.sell_outlined),
                title: Text(tag.displayName),
                onTap: () => Navigator.pop(context, tag.id),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _bulkBusy = true);
    try {
      final inserted = await ref
          .read(organizationRepositoryProvider)
          .addTagsToMany(selected.map((t) => t.id), [picked]);
      ref.read(dataRevisionProvider.notifier).bump();
      _exitSelection();
      if (mounted) {
        showAppSnackBar(
          context,
          inserted == 0
              ? 'Tag already on those entries.'
              : 'Tag added to $inserted entries.',
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not add tag: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _bulkBusy = false);
    }
  }
}

class _BulkActionBar extends StatelessWidget {
  const _BulkActionBar({
    required this.selectedCount,
    required this.busy,
    required this.onCategory,
    required this.onTag,
    required this.onExport,
    required this.onDelete,
  });

  final int selectedCount;
  final bool busy;
  final VoidCallback onCategory;
  final VoidCallback onTag;
  final VoidCallback onExport;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final disabled = busy || selectedCount == 0;
    return Material(
      elevation: 8,
      color: AppColors.card(context),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              _BulkBarButton(
                icon: Icons.category_outlined,
                label: 'Category',
                onPressed: disabled ? null : onCategory,
              ),
              _BulkBarButton(
                icon: Icons.sell_outlined,
                label: 'Tag',
                onPressed: disabled ? null : onTag,
              ),
              _BulkBarButton(
                icon: Icons.download_rounded,
                label: 'Export',
                onPressed: disabled ? null : onExport,
              ),
              _BulkBarButton(
                icon: Icons.delete_outline_rounded,
                label: 'Delete',
                color: Theme.of(context).colorScheme.error,
                onPressed: disabled ? null : onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BulkBarButton extends StatelessWidget {
  const _BulkBarButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: TextButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: Text(label),
        style: TextButton.styleFrom(
          foregroundColor: color ?? Theme.of(context).colorScheme.primary,
        ),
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
    if (filter.entityId != null) {
      final entityName = ref
          .watch(allEntityLedgersProvider)
          .value
          ?.where((ledger) => ledger.entity.id == filter.entityId)
          .map((ledger) => ledger.entity.displayName)
          .firstOrNull;
      add(entityName ?? 'Entity', (value) => value.copyWith(entityId: null));
    }
    if (filter.description != null && filter.description!.trim().isNotEmpty) {
      add(
        filter.description!.trim(),
        (value) => value.copyWith(description: null),
      );
    }
    if (filter.createdBy != null && filter.createdBy!.trim().isNotEmpty) {
      add(
        'by ${filter.createdBy!.trim()}',
        (value) => value.copyWith(createdBy: null),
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
