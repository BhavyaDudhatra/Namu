import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/services/excel_export_service.dart';
import '../../../core/services/pdf_export_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/models/overdue.dart';
import '../../../shared/models/report_data.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/export_sheet.dart';
import '../../../shared/widgets/ledger_tiles.dart';
import '../../entities/presentation/entity_detail_screen.dart';
import 'overdue_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';

/// Reports built entirely from the local ledger. Every figure below is derived
/// from real transaction rows for the selected date range.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  int _bucket = 2; // 0 daily, 1 weekly, 2 monthly, 3 yearly
  bool _exporting = false;

  @override
  Widget build(BuildContext context) {
    final reportValue = ref.watch(reportDataProvider);
    final filter = ref.watch(reportFilterProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          AppStrings.of(ref.watch(appSettingsProvider).value?.language).reports,
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Export report',
            enabled: !_exporting,
            onSelected: (value) {
              if (value == 'excel') _exportExcel();
              if (value == 'pdf') _exportPdf();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'excel',
                child: _MenuRow(
                  icon: Icons.grid_on_rounded,
                  label: 'Export Excel workbook',
                ),
              ),
              PopupMenuItem(
                value: 'pdf',
                child: _MenuRow(
                  icon: Icons.picture_as_pdf_outlined,
                  label: 'Export PDF report',
                ),
              ),
            ],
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
      body: SafeArea(
        bottom: false,
        child: AsyncView<ReportData>(
          value: reportValue,
          onRetry: () => ref.invalidate(reportDataProvider),
          data: (report) => RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(reportDataProvider);
              await ref.read(reportDataProvider.future);
            },
            child: ListView(
              padding: pagePadding(context),
              children: [
                _PresetBar(filter: filter),
                const SizedBox(height: 10),
                _EntityTypeBar(filter: filter),
                _SavedFiltersRow(filter: filter),
                if (filter.preset == ReportDatePreset.custom)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _RangeTile(filter: filter),
                  ),
                const SizedBox(height: 16),
                _SummaryHero(report: report),
                const SectionTitle(
                  title: 'Period breakdown',
                  subtitle: 'Choose how the same transactions are grouped',
                ),
                _BucketSelector(
                  selected: _bucket,
                  onChanged: (value) => setState(() => _bucket = value),
                ),
                const SizedBox(height: 10),
                _AggregateCard(rows: _aggregates(report)),
                const SectionTitle(
                  title: 'Send vs receive',
                  subtitle: 'Six-month trend and payment instruments',
                ),
                AppCard(
                  child: MonthlySendReceiveChart(
                    points: report.monthlySendReceive,
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: PaymentModeDonut(
                    modes: report.paymentModes
                        .map(
                          (mode) => PaymentModeAmount(
                            modeKey: mode.modeKey,
                            label: mode.label,
                            count: mode.count,
                            amountPaise: mode.totalPaise,
                          ),
                        )
                        .toList(),
                  ),
                ),
                const SectionTitle(
                  title: 'Outstanding balances',
                  subtitle: 'All-time position — not limited to this period',
                ),
                Row(
                  children: [
                    Expanded(
                      child: _OutstandingCard(
                        label: 'Receivables — to get back',
                        amountPaise: report.totalReceivablesPaise,
                        count: report.receivables.length,
                        color: AppColors.positive(context),
                        icon: Icons.south_west_rounded,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _OutstandingCard(
                        label: 'Payables — to repay',
                        amountPaise: report.totalPayablesPaise,
                        count: report.payables.length,
                        color: AppColors.negative(context),
                        icon: Icons.north_east_rounded,
                      ),
                    ),
                  ],
                ),
                if (report.receivables.isNotEmpty) ...[
                  const SectionTitle(title: 'Who owes you'),
                  _LedgerCard(
                    ledgers: report.receivables.take(6).toList(),
                    emptyMessage: 'No one owes you right now.',
                  ),
                ],
                if (report.payables.isNotEmpty) ...[
                  const SectionTitle(title: 'Whom you owe'),
                  _LedgerCard(
                    ledgers: report.payables.take(6).toList(),
                    emptyMessage: 'You do not owe anyone right now.',
                  ),
                ],
                if (report.overdueSummary != null) ...[
                  SectionTitle(
                    title: 'Aging & overdue',
                    subtitle: 'Outstanding receivable and payable amounts, not period cash flow',
                    actionLabel: 'Manage',
                    onAction: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const OverdueScreen()),
                    ),
                  ),
                  _AgingSection(summary: report.overdueSummary!),
                ],
                const SectionTitle(title: 'Analytics'),
                _AnalyticsCard(report: report),
                const SectionTitle(
                  title: 'Cashflow insights',
                  subtitle: 'Net money flow (received − sent) in this period',
                ),
                _CashflowInsightsCard(report: report),
                if (report.entityStats.isNotEmpty) ...[
                  const SectionTitle(
                    title: 'Entity activity in this period',
                    subtitle: 'Ranked by total volume',
                  ),
                  _EntityStatsCard(stats: report.entityStats),
                ],
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _exporting ? null : _exportExcel,
                        icon: const Icon(Icons.grid_on_rounded, size: 18),
                        label: const Text('Excel'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _exporting ? null : _exportPdf,
                        icon: const Icon(
                          Icons.picture_as_pdf_outlined,
                          size: 18,
                        ),
                        label: const Text('PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Generated ${AppDate.displayDateTime(report.generatedAt, AppDate.isoTime(report.generatedAt))} · '
                  '${report.transactionCount} entries in range',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.muted(context),
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<ReportAggregate> _aggregates(ReportData report) {
    return switch (_bucket) {
      0 => report.daily,
      1 => report.weekly,
      2 => report.monthly,
      _ => report.yearly,
    };
  }

  Future<void> _exportExcel() async {
    final report = ref.read(reportDataProvider).value;
    if (report == null) return;
    setState(() => _exporting = true);
    try {
      final bytes = ExcelExportService.buildCompleteWorkbook(
        transactions: report.transactions,
        ledgers: report.entityLedgers,
      );
      if (!mounted) return;
      await showExportOptions(
        context,
        bytes: bytes,
        fileName: ExcelExportService.completeFileName(),
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        title: 'NAMU Excel workbook',
        subtitle:
            'All transactions, people and business ledgers, outstanding '
            'balances and a financial summary.',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not build the workbook: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _exportPdf() async {
    final report = ref.read(reportDataProvider).value;
    if (report == null) return;
    setState(() => _exporting = true);
    try {
      final bytes = await PdfExportService.buildReportPdf(report);
      if (!mounted) return;
      await showExportOptions(
        context,
        bytes: bytes,
        fileName: 'NAMU_report_${_fileStamp(DateTime.now())}.pdf',
        mimeType: 'application/pdf',
        title: 'NAMU PDF report',
        subtitle:
            'Branded report with summary, transactions, totals and '
            'outstanding balances.',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not build the PDF: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  static String _fileStamp(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    return '${value.year}${two(value.month)}${two(value.day)}_'
        '${two(value.hour)}${two(value.minute)}';
  }
}

class _PresetBar extends ConsumerWidget {
  const _PresetBar({required this.filter});

  final ReportFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ReportDatePreset.values
        .where((preset) => preset != ReportDatePreset.custom)
        .toList();
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final preset in items)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(preset.label),
                selected: filter.preset == preset,
                onSelected: (_) => ref
                    .read(reportFilterProvider.notifier)
                    .patch((current) => current.copyWith(preset: preset)),
              ),
            ),
          ChoiceChip(
            label: const Text('Custom'),
            selected: filter.preset == ReportDatePreset.custom,
            onSelected: (_) => _pickCustom(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustom(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: filter.preset == ReportDatePreset.custom
          ? DateTimeRange(start: filter.start, end: filter.end)
          : DateTimeRange(start: filter.start, end: filter.end),
      helpText: 'Report date range',
    );
    if (range == null) return;
    ref
        .read(reportFilterProvider.notifier)
        .patch(
          (current) => current.copyWith(
            preset: ReportDatePreset.custom,
            customStart: range.start,
            customEnd: range.end,
          ),
        );
  }
}

class _EntityTypeBar extends ConsumerWidget {
  const _EntityTypeBar({required this.filter});

  final ReportFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final values = <EntityType?>[null, EntityType.person, EntityType.business];
    return Row(
      children: [
        Icon(
          Icons.filter_alt_outlined,
          size: 17,
          color: AppColors.muted(context),
        ),
        const SizedBox(width: 8),
        for (final value in values)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(value?.pluralLabel ?? 'Everyone'),
              selected: filter.entityType == value,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => ref
                  .read(reportFilterProvider.notifier)
                  .patch((current) => current.copyWith(entityType: value)),
            ),
          ),
      ],
    );
  }
}

class _SavedFiltersRow extends ConsumerWidget {
  const _SavedFiltersRow({required this.filter});

  final ReportFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedReportFiltersProvider).value ?? const [];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SizedBox(
        height: 42,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ActionChip(
                avatar: const Icon(Icons.bookmark_add_outlined, size: 16),
                label: const Text('Save current filter'),
                onPressed: () => _saveCurrent(context, ref),
              ),
            ),
            for (final item in saved)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InputChip(
                  label: Text(item.name),
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      ref.read(reportFilterProvider.notifier).set(item.filter),
                  onDeleted: () async {
                    await ref
                        .read(settingsRepositoryProvider)
                        .deleteSavedReportFilter(item.name);
                    ref.read(dataRevisionProvider.notifier).bump();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveCurrent(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save this filter'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Filter name',
            hintText: 'e.g. This month, people only',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final clean = name?.trim() ?? '';
    if (clean.isEmpty || !context.mounted) return;
    await ref
        .read(settingsRepositoryProvider)
        .addSavedReportFilter(clean, filter);
    ref.read(dataRevisionProvider.notifier).bump();
    if (context.mounted) {
      showAppSnackBar(context, 'Saved filter "$clean".');
    }
  }
}

class _RangeTile extends ConsumerWidget {
  const _RangeTile({required this.filter});

  final ReportFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(
            Icons.date_range_rounded,
            size: 19,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${AppDate.displayDate(filter.start)} – '
              '${AppDate.displayDate(filter.end)}',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () async {
              final now = DateTime.now();
              final range = await showDateRangePicker(
                context: context,
                firstDate: DateTime(2000),
                lastDate: DateTime(now.year + 2, 12, 31),
                initialDateRange: DateTimeRange(
                  start: filter.start,
                  end: filter.end,
                ),
                helpText: 'Report date range',
              );
              if (range == null) return;
              ref
                  .read(reportFilterProvider.notifier)
                  .patch(
                    (current) => current.copyWith(
                      preset: ReportDatePreset.custom,
                      customStart: range.start,
                      customEnd: range.end,
                    ),
                  );
            },
            child: const Text('Change'),
          ),
        ],
      ),
    );
  }
}

class _SummaryHero extends StatelessWidget {
  const _SummaryHero({required this.report});

  final ReportData report;

  @override
  Widget build(BuildContext context) {
    // Cashflow net is received − sent: positive means received more.
    final net = report.cashflowNetPaise;
    final netColor = net >= 0
        ? AppColors.positive(context)
        : AppColors.negative(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.emerald.withValues(alpha: 0.24),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  report.filter.label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${report.transactionCount} entries',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Net cash flow',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.72),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.format(net, showSign: true),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeroValue(
                  label: 'Sent',
                  value: Money.format(report.totalSentPaise),
                  icon: Icons.north_east_rounded,
                ),
              ),
              Container(
                width: 1,
                height: 30,
                color: Colors.white.withValues(alpha: 0.18),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _HeroValue(
                  label: 'Received',
                  value: Money.format(report.totalReceivedPaise),
                  icon: Icons.south_west_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(
                  net > 0
                      ? Icons.trending_up_rounded
                      : net < 0
                      ? Icons.trending_down_rounded
                      : Icons.trending_flat_rounded,
                  color: net >= 0
                      ? const Color(0xFF8AE8C6)
                      : const Color(0xFFFFB4A8),
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    net > 0
                        ? 'You received more than you sent in this period.'
                        : net < 0
                        ? 'You sent more than you received in this period.'
                        : report.transactionCount == 0
                        ? 'No transactions in this period.'
                        : 'Sent and received balance out in this period.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 10.5,
                      height: 1.35,
                    ),
                  ),
                ),
                Text(
                  Money.compact(net.abs()),
                  style: TextStyle(
                    color: netColor == AppColors.negative(context)
                        ? const Color(0xFFFFB4A8)
                        : const Color(0xFF8AE8C6),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroValue extends StatelessWidget {
  const _HeroValue({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.7)),
        const SizedBox(width: 6),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BucketSelector extends StatelessWidget {
  const _BucketSelector({required this.selected, required this.onChanged});

  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    const labels = ['Daily', 'Weekly', 'Monthly', 'Yearly'];
    return Row(
      children: [
        for (var index = 0; index < labels.length; index++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: index == labels.length - 1 ? 0 : 6,
              ),
              child: ChoiceChip(
                label: SizedBox(
                  width: double.infinity,
                  child: Text(labels[index], textAlign: TextAlign.center),
                ),
                selected: selected == index,
                onSelected: (_) => onChanged(index),
              ),
            ),
          ),
      ],
    );
  }
}

class _AggregateCard extends StatelessWidget {
  const _AggregateCard({required this.rows});

  final List<ReportAggregate> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return const AppCard(
        child: EmptyState(
          compact: true,
          icon: Icons.bar_chart_rounded,
          title: 'No activity in this range',
          message: 'Record or widen the date range to see a breakdown.',
        ),
      );
    }
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
      child: Column(
        children: [
          for (var index = 0; index < rows.length; index++) ...[
            _AggregateRow(row: rows[index]),
            if (index < rows.length - 1)
              Divider(height: 1, color: AppColors.lineColor(context)),
          ],
        ],
      ),
    );
  }
}

class _AggregateRow extends StatelessWidget {
  const _AggregateRow({required this.row});

  final ReportAggregate row;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${row.count} ${row.count == 1 ? 'entry' : 'entries'}',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.muted(context), fontSize: 10),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  Money.format(row.sentPaise),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.negative(context),
                    fontWeight: FontWeight.w600,
                    fontSize: 10.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  Money.format(row.receivedPaise),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.positive(context),
                    fontWeight: FontWeight.w600,
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 78,
            child: Text(
              Money.format(row.netPaise, showSign: true),
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(fontWeight: FontWeight.w700, fontSize: 10.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _OutstandingCard extends StatelessWidget {
  const _OutstandingCard({
    required this.label,
    required this.amountPaise,
    required this.count,
    required this.color,
    required this.icon,
  });

  final String label;
  final int amountPaise;
  final int count;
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
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 15, color: color),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppColors.muted(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.format(amountPaise),
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '$count ${count == 1 ? 'account' : 'accounts'}',
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.muted(context), fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _LedgerCard extends StatelessWidget {
  const _LedgerCard({required this.ledgers, required this.emptyMessage});

  final List<EntityLedger> ledgers;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        children: [
          if (ledgers.isEmpty)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                emptyMessage,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
            ),
          for (var index = 0; index < ledgers.length; index++) ...[
            EntityTile(
              ledger: ledgers[index],
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      EntityDetailScreen(entityId: ledgers[index].entity.id!),
                ),
              ),
            ),
            if (index < ledgers.length - 1)
              Divider(
                height: 1,
                indent: 68,
                color: AppColors.lineColor(context),
              ),
          ],
        ],
      ),
    );
  }
}

class _AgingSection extends StatelessWidget {
  const _AgingSection({required this.summary});

  final OverdueSummary summary;

  @override
  Widget build(BuildContext context) {
    final overdues = summary.overdue.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _OutstandingCard(
                label: 'Overdue',
                amountPaise: summary.totalOverduePaise,
                count: summary.overdueTransactionCount,
                color: AppColors.danger,
                icon: Icons.warning_amber_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _OutstandingCard(
                label: 'Receivable',
                amountPaise: summary.totalRecoverableOutstandingPaise,
                count: summary.receivableOverdueEntityCount,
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
              child: _OutstandingCard(
                label: 'Payable overdue',
                amountPaise: summary.payableOverduePaise,
                count: summary.payableOverdueTransactionCount,
                color: AppColors.danger,
                icon: Icons.warning_amber_rounded,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _OutstandingCard(
                label: 'Payable',
                amountPaise: summary.totalPayableOutstandingPaise,
                count: summary.payableOverdueEntityCount,
                color: AppColors.negative(context),
                icon: Icons.account_balance_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AppCard(child: AgingBucketsChart(summary: summary.aging)),
        if (summary.creditLimitWarnings.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: InfoBanner(
              icon: Icons.credit_card_off_outlined,
              message:
                  '${summary.creditLimitWarnings.length} entity credit '
                  'limit${summary.creditLimitWarnings.length == 1 ? '' : 's'} '
                  'exceeded. Warnings do not block transactions.',
              color: AppColors.warning,
            ),
          ),
        if (summary.entities.isNotEmpty) ...[
          SectionTitle(
            title: 'Entity-wise overdue',
            subtitle: 'Active receivable and payable obligations by entity',
            padding: const EdgeInsets.fromLTRB(2, 20, 2, 8),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              children: [
                for (var i = 0; i < summary.entities.length; i++) ...[
                  _OverdueEntityRow(entity: summary.entities[i]),
                  if (i < summary.entities.length - 1)
                    Divider(
                      height: 1,
                      indent: 62,
                      color: AppColors.lineColor(context),
                    ),
                ],
              ],
            ),
          ),
        ],
        if (overdues.isNotEmpty) ...[
          SectionTitle(
            title: 'Oldest overdue transactions',
            subtitle: 'Open a transaction to review or link a repayment',
            padding: const EdgeInsets.fromLTRB(2, 20, 2, 8),
          ),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              children: [
                for (var i = 0; i < overdues.length; i++) ...[
                  _OverdueTransactionRow(exposure: overdues[i]),
                  if (i < overdues.length - 1)
                    Divider(
                      height: 1,
                      indent: 16,
                      color: AppColors.lineColor(context),
                    ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _OverdueEntityRow extends StatelessWidget {
  const _OverdueEntityRow({required this.entity});

  final EntityOverdueSummary entity;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => EntityDetailScreen(entityId: entity.entityId),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                    '${entity.overdueCount} overdue · '
                    '${entity.creditLimitStatus.hasLimit ? (entity.creditLimitStatus.isExceeded ? 'limit exceeded' : 'within limit') : 'no limit'}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: entity.creditLimitStatus.isExceeded
                          ? AppColors.danger
                          : AppColors.muted(context),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              Money.format(entity.overduePaise),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: entity.overduePaise > 0
                    ? AppColors.danger
                    : AppColors.muted(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverdueTransactionRow extends StatelessWidget {
  const _OverdueTransactionRow({required this.exposure});

  final RecoverableExposure exposure;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      leading: const Icon(
        Icons.warning_amber_rounded,
        color: AppColors.danger,
        size: 20,
      ),
      title: Text(
        exposure.entityName,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        '${exposure.direction.label} · ${exposure.daysOverdue} days · '
        '${exposure.dueLabel}',
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: AppColors.muted(context)),
      ),
      trailing: Text(
        Money.format(exposure.outstandingPaise),
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TransactionDetailScreen(transactionId: exposure.id),
        ),
      ),
    );
  }
}

class _AnalyticsCard extends StatelessWidget {
  const _AnalyticsCard({required this.report});

  final ReportData report;

  @override
  Widget build(BuildContext context) {
    final average = report.averageTransactionPaise.round();
    final top = report.topEntity;
    return AppCard(
      child: Column(
        children: [
          _AnalyticsRow(
            icon: Icons.calculate_outlined,
            label: 'Average transaction',
            value: Money.format(average),
          ),
          _AnalyticsRow(
            icon: Icons.swap_vert_rounded,
            label: 'Total volume',
            value: Money.format(
              report.totalSentPaise + report.totalReceivedPaise,
            ),
          ),
          _AnalyticsRow(
            icon: Icons.check_circle_outline_rounded,
            label: 'Settled accounts',
            value: '${report.settled.length}',
          ),
          _AnalyticsRow(
            icon: Icons.storefront_outlined,
            label: 'Most active entity',
            value: top == null ? '—' : top.entityName,
            subtitle: top == null
                ? null
                : '${Money.format(top.volumePaise)} · ${top.count} entries',
            last: true,
          ),
        ],
      ),
    );
  }
}

class _CashflowInsightsCard extends StatelessWidget {
  const _CashflowInsightsCard({required this.report});

  final ReportData report;

  String _monthLabel(MonthAmountPoint? point) =>
      point == null ? '—' : AppDate.displayMonthYear(point.month);

  int _monthNet(MonthAmountPoint? point) =>
      point == null ? 0 : point.receivedPaise - point.sentPaise;

  @override
  Widget build(BuildContext context) {
    final largest = report.largestTransaction;
    final net = report.cashflowNetPaise;
    return AppCard(
      child: Column(
        children: [
          _AnalyticsRow(
            icon: Icons.waterfall_chart_rounded,
            label: 'Net cashflow',
            value: Money.format(net.abs()),
            subtitle: net == 0
                ? 'Balanced this period'
                : net > 0
                ? 'More received than sent'
                : 'More sent than received',
          ),
          _AnalyticsRow(
            icon: Icons.trending_up_rounded,
            label: 'Strongest month',
            value: _monthLabel(report.bestCashflowMonth),
            subtitle: report.bestCashflowMonth == null
                ? null
                : _monthNet(report.bestCashflowMonth) >= 0
                ? '${Money.format(_monthNet(report.bestCashflowMonth))} net in'
                : '${Money.format(_monthNet(report.bestCashflowMonth).abs())} net out',
          ),
          _AnalyticsRow(
            icon: Icons.trending_down_rounded,
            label: 'Weakest month',
            value: _monthLabel(report.worstCashflowMonth),
            subtitle: report.worstCashflowMonth == null
                ? null
                : _monthNet(report.worstCashflowMonth) < 0
                ? '${Money.format(_monthNet(report.worstCashflowMonth).abs())} net out'
                : '${Money.format(_monthNet(report.worstCashflowMonth))} net in',
          ),
          _AnalyticsRow(
            icon: Icons.date_range_rounded,
            label: 'Average monthly net',
            value: Money.format(report.averageMonthlyNetPaise.abs()),
            subtitle:
                '${report.sentCount} sends · ${report.receivedCount} receives',
          ),
          _AnalyticsRow(
            icon: Icons.stars_rounded,
            label: 'Largest entry',
            value: largest == null ? '—' : Money.format(largest.amountPaise),
            subtitle: largest == null
                ? null
                : '${largest.entityName} · ${largest.dateLabel}',
            last: true,
          ),
        ],
      ),
    );
  }
}

class _AnalyticsRow extends StatelessWidget {
  const _AnalyticsRow({
    required this.icon,
    required this.label,
    required this.value,
    this.subtitle,
    this.last = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? subtitle;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.muted(context)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.muted(context)),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.muted(context),
                    fontSize: 9.5,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EntityStatsCard extends StatelessWidget {
  const _EntityStatsCard({required this.stats});

  final List<EntityPeriodStats> stats;

  @override
  Widget build(BuildContext context) {
    final sorted = [...stats]
      ..sort((a, b) => b.volumePaise.compareTo(a.volumePaise));
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        children: [
          for (var index = 0; index < sorted.length; index++) ...[
            InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      EntityDetailScreen(entityId: sorted[index].entityId),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    EntityAvatar(
                      name: sorted[index].entityName,
                      type: sorted[index].entityType,
                      size: 38,
                      archived: sorted[index].isArchived,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sorted[index].entityName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${sorted[index].count} entries · '
                            'sent ${Money.compact(sorted[index].sentPaise)} · '
                            'received ${Money.compact(sorted[index].receivedPaise)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: AppColors.muted(context),
                                  fontSize: 9.8,
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      Money.format(sorted[index].outstandingPaise.abs()),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: sorted[index].outstandingPaise >= 0
                            ? AppColors.positive(context)
                            : AppColors.negative(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (index < sorted.length - 1)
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

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 19), const SizedBox(width: 10), Text(label)],
    );
  }
}
