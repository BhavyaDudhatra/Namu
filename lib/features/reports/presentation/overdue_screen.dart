import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/overdue.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';
import '../../transactions/presentation/transaction_form_screen.dart';

/// Dedicated recovery workspace. Every figure comes from overdueReportProvider,
/// which uses the same allocation-aware FinanceService calculations as Home,
/// Reports and entity profiles.
class OverdueScreen extends ConsumerWidget {
  const OverdueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(overdueReportProvider);
    final filter = ref.watch(overdueFilterProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Overdue management'),
        actions: [
          Badge(
            isLabelVisible: filter.activeCount > 0,
            label: Text('${filter.activeCount}'),
            child: IconButton(
              tooltip: 'More filters',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => _openFilterSheet(context, ref),
            ),
          ),
          IconButton(
            tooltip: 'Record repayment',
            icon: const Icon(Icons.south_west_rounded),
            onPressed: () => _openRepaymentForm(context),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<OverdueReport>(
          value: value,
          onRetry: () => ref.invalidate(overdueReportProvider),
          data: (report) => RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(overdueReportProvider);
              await ref.read(overdueReportProvider.future);
            },
            child: ListView(
              padding: pagePadding(context),
              children: [
                _SummaryGrid(summary: report.summary),
                _FilterBar(filter: filter),
                const SectionTitle(
                  title: 'Aging buckets',
                  subtitle: 'Outstanding amount by how late it is',
                ),
                AppCard(
                  child: AgingBucketsChart(summary: report.summary.aging),
                ),
                if (report.summary.creditLimitWarnings.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  InfoBanner(
                    icon: Icons.credit_card_off_outlined,
                    message:
                        '${report.summary.creditLimitWarnings.length} '
                        'entity limit${report.summary.creditLimitWarnings.length == 1 ? '' : 's'} exceeded. '
                        'Warnings never block a transaction.',
                    color: AppColors.warning,
                  ),
                ],
                if (report.summary.passedExpectedReturns.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  InfoBanner(
                    icon: Icons.event_busy_outlined,
                    message:
                        '${report.summary.passedExpectedReturns.length} '
                        'expected return date'
                        '${report.summary.passedExpectedReturns.length == 1 ? ' has' : 's have'} '
                        'passed. Review and update due dates if needed.',
                    color: AppColors.warning,
                  ),
                ],
                SectionTitle(
                  title: 'Obligations',
                  subtitle:
                      '${report.transactions.length} '
                      '${report.transactions.length == 1 ? 'entry' : 'entries'} after filters',
                ),
                _ExposureCard(
                  items: report.transactions,
                  emptyMessage: report.summary.exposures.isEmpty
                      ? 'No receivable or payable obligation is currently outstanding.'
                      : 'No transaction matches these filters.',
                ),
                if (report.summary.entities.isNotEmpty) ...[
                  const SectionTitle(
                    title: 'By entity',
                    subtitle: 'Ranked by overdue amount',
                  ),
                  _EntityCard(summary: report.summary),
                ],
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openFilterSheet(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const OverdueFilterSheet(),
    );
  }

  void _openRepaymentForm(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            const TransactionFormScreen(initialType: TransactionType.receive),
      ),
    );
  }
}

class _SummaryGrid extends StatelessWidget {
  const _SummaryGrid({required this.summary});

  final OverdueSummary summary;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                label: 'Total overdue',
                value: Money.format(summary.totalOverduePaise),
                caption: '${summary.overdueTransactionCount} transactions',
                color: AppColors.danger,
                icon: Icons.warning_amber_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SummaryCard(
                label: 'Receivable',
                value: Money.format(summary.totalRecoverableOutstandingPaise),
                caption:
                    '${summary.receivableOverdueEntityCount} entities overdue',
                color: AppColors.emerald,
                icon: Icons.account_balance_wallet_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                label: 'Payable overdue',
                value: Money.format(summary.payableOverduePaise),
                caption:
                    '${summary.payableOverdueTransactionCount} transactions',
                color: AppColors.danger,
                icon: Icons.warning_amber_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SummaryCard(
                label: 'Payable',
                value: Money.format(summary.totalPayableOutstandingPaise),
                caption:
                    '${summary.payableOverdueEntityCount} entities overdue',
                color: AppColors.gold,
                icon: Icons.account_balance_outlined,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.label,
    required this.value,
    required this.caption,
    required this.color,
    required this.icon,
  });

  final String label;
  final String value;
  final String caption;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: AppColors.muted(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700, color: color),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.muted(context)),
          ),
        ],
      ),
    );
  }
}

class _FilterBar extends ConsumerWidget {
  const _FilterBar({required this.filter});

  final OverdueFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 7,
            runSpacing: 4,
            children: [
              for (final option in OverdueDueFilter.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: filter.dueFilter == option,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => ref
                      .read(overdueFilterProvider.notifier)
                      .patch((current) => current.copyWith(dueFilter: option)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<OverdueSort>(
                  initialValue: filter.sort,
                  decoration: const InputDecoration(
                    labelText: 'Sort',
                    isDense: true,
                  ),
                  items: [
                    for (final sort in OverdueSort.values)
                      DropdownMenuItem(value: sort, child: Text(sort.label)),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    ref
                        .read(overdueFilterProvider.notifier)
                        .patch((current) => current.copyWith(sort: value));
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<AgingBucket?>(
                  initialValue: filter.agingBucket,
                  decoration: const InputDecoration(
                    labelText: 'Bucket',
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem<AgingBucket?>(
                      value: null,
                      child: Text('All buckets'),
                    ),
                    for (final bucket in AgingBucket.values)
                      DropdownMenuItem<AgingBucket?>(
                        value: bucket,
                        child: Text(bucket.label),
                      ),
                  ],
                  onChanged: (value) => ref
                      .read(overdueFilterProvider.notifier)
                      .patch((current) => current.copyWith(agingBucket: value)),
                ),
              ),
            ],
          ),
          if (filter.activeCount > 0)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () =>
                    ref.read(overdueFilterProvider.notifier).clearAll(),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Clear filters'),
              ),
            ),
        ],
      ),
    );
  }
}

class _ExposureCard extends StatelessWidget {
  const _ExposureCard({required this.items, required this.emptyMessage});

  final List<RecoverableExposure> items;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return AppCard(
        child: EmptyState(
          compact: true,
          icon: Icons.task_alt_rounded,
          title: 'Nothing to review',
          message: emptyMessage,
        ),
      );
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        children: [
          for (var index = 0; index < items.length; index++) ...[
            _ExposureTile(item: items[index]),
            if (index < items.length - 1)
              Divider(
                height: 1,
                indent: 16,
                color: AppColors.lineColor(context),
              ),
          ],
        ],
      ),
    );
  }
}

class _ExposureTile extends StatelessWidget {
  const _ExposureTile({required this.item});

  final RecoverableExposure item;

  void _openDetail(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(transactionId: item.id),
      ),
    );
  }

  void _openRepayment(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          initialType: item.isPayable
              ? TransactionType.send
              : TransactionType.receive,
          initialEntityId: item.entityId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overdue = item.isOverdue;
    final color = overdue ? AppColors.danger : AppColors.emerald;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.12),
        child: Icon(
          overdue ? Icons.warning_amber_rounded : Icons.schedule_rounded,
          color: color,
          size: 19,
        ),
      ),
      title: Text(
        item.entityName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Text(
          '${item.direction.label} · ${item.dueLabel} · '
          '${item.agingBucket.shortLabel}',
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: overdue ? color : AppColors.muted(context)),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Money.format(item.outstandingPaise),
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                'TX #${item.id}',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.muted(context), fontSize: 9.5),
              ),
            ],
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: item.isPayable
                ? 'Record repayment sent'
                : 'Record repayment received',
            icon: Icon(
              item.isPayable
                  ? Icons.north_east_rounded
                  : Icons.south_west_rounded,
              size: 19,
            ),
            color: AppColors.positive(context),
            onPressed: () => _openRepayment(context),
          ),
        ],
      ),
      onTap: () => _openDetail(context),
    );
  }
}

class _EntityCard extends StatelessWidget {
  const _EntityCard({required this.summary});

  final OverdueSummary summary;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        children: [
          for (var index = 0; index < summary.entities.length; index++) ...[
            _EntityRow(entity: summary.entities[index]),
            if (index < summary.entities.length - 1)
              Divider(
                height: 1,
                indent: 62,
                color: AppColors.lineColor(context),
              ),
          ],
        ],
      ),
    );
  }
}

class _EntityRow extends StatelessWidget {
  const _EntityRow({required this.entity});

  final EntityOverdueSummary entity;

  @override
  Widget build(BuildContext context) {
    final status = entity.creditLimitStatus;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          EntityAvatar(
            name: entity.entityName,
            type: entity.entityType,
            size: 38,
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entity.entityName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  'Overdue ${Money.format(entity.overduePaise)} · '
                  '${entity.overdueCount} entries'
                  '${status.isExceeded ? ' · Limit exceeded' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: status.isExceeded
                        ? AppColors.danger
                        : AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
          Text(
            Money.compact(entity.outstandingPaise),
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class OverdueFilterSheet extends ConsumerStatefulWidget {
  const OverdueFilterSheet({super.key});

  @override
  ConsumerState<OverdueFilterSheet> createState() => _OverdueFilterSheetState();
}

class _OverdueFilterSheetState extends ConsumerState<OverdueFilterSheet> {
  final _formKey = GlobalKey<FormState>();
  late DateTime? _from;
  late DateTime? _to;
  late int? _entityId;
  ObligationDirection? _direction;
  late final TextEditingController _min;
  late final TextEditingController _max;

  @override
  void initState() {
    super.initState();
    final filter = ref.read(overdueFilterProvider);
    _from = filter.dateFrom;
    _to = filter.dateTo;
    _entityId = filter.entityId;
    _direction = filter.direction;
    _min = TextEditingController(
      text: filter.minOutstandingPaise == null
          ? ''
          : Money.toInput(filter.minOutstandingPaise!),
    );
    _max = TextEditingController(
      text: filter.maxOutstandingPaise == null
          ? ''
          : Money.toInput(filter.maxOutstandingPaise!),
    );
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  int? _parse(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return Money.parseToPaise(trimmed);
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: _from == null || _to == null
          ? null
          : DateTimeRange(start: _from!, end: _to!),
      helpText: 'Due date range',
    );
    if (range == null) return;
    setState(() {
      _from = range.start;
      _to = range.end;
    });
  }

  void _apply() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    ref
        .read(overdueFilterProvider.notifier)
        .patch(
          (current) => current.copyWith(
            entityId: _entityId,
            dateFrom: _from,
            dateTo: _to,
            minOutstandingPaise: _parse(_min.text),
            maxOutstandingPaise: _parse(_max.text),
            direction: _direction,
          ),
        );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final entities = ref.watch(allEntityLedgersProvider);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Filter obligation entries',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'Due dates use due_date first, then expected return date.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All obligations'),
                    selected: _direction == null,
                    onSelected: (_) => setState(() => _direction = null),
                  ),
                  for (final direction in ObligationDirection.values)
                    ChoiceChip(
                      label: Text(direction.label),
                      selected: _direction == direction,
                      onSelected: (_) => setState(() => _direction = direction),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.date_range_rounded),
                title: Text(
                  _from == null || _to == null
                      ? 'Any due date'
                      : '${AppDate.displayDate(_from!)} – '
                            '${AppDate.displayDate(_to!)}',
                ),
                trailing: TextButton(
                  onPressed: _pickRange,
                  child: const Text('Choose'),
                ),
              ),
              DropdownButtonFormField<int?>(
                initialValue: _entityId,
                decoration: const InputDecoration(
                  labelText: 'Entity',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Everyone'),
                  ),
                  ...entities.value?.map(
                        (ledger) => DropdownMenuItem<int?>(
                          value: ledger.entity.id,
                          child: Text(ledger.entity.displayName),
                        ),
                      ) ??
                      const <DropdownMenuItem<int?>>[],
                ],
                onChanged: (value) => setState(() => _entityId = value),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _min,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Min outstanding',
                        prefixText: '₹ ',
                      ),
                      validator: (value) => value?.trim().isEmpty ?? true
                          ? null
                          : (_parse(value!) == null ? 'Invalid amount' : null),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _max,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Max outstanding',
                        prefixText: '₹ ',
                      ),
                      validator: (value) => value?.trim().isEmpty ?? true
                          ? null
                          : (_parse(value!) == null ? 'Invalid amount' : null),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        ref.read(overdueFilterProvider.notifier).clearAll();
                        Navigator.of(context).pop();
                      },
                      child: const Text('Clear all'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _apply,
                      child: const Text('Apply'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
