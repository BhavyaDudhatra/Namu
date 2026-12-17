import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/overdue.dart';
import '../../../shared/models/report_data.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/ledger_tiles.dart';
import '../data/quick_spends.dart';
import '../../entities/presentation/entity_detail_screen.dart';
import '../../entities/presentation/entity_form_screen.dart';
import '../../reminders/presentation/reminders_screen.dart';
import '../../search/presentation/global_search_screen.dart';
import '../../reports/presentation/overdue_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';
import '../../transactions/presentation/transaction_form_screen.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dashboard = ref.watch(dashboardProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Text(
                'N',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  AppConstants.appName,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2,
                  ),
                ),
                Text(
                  AppDate.displayDate(DateTime.now()),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.muted(context),
                    fontSize: 10,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ],
        ),
        actions: const [
          _GlobalSearchAction(),
          _RemindersAction(),
          _SettingsAction(),
          SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => showQuickActionsSheet(context, ref),
        tooltip: 'Quick actions',
        child: const Icon(Icons.add_rounded, size: 28),
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<DashboardData>(
          value: dashboard,
          onRetry: () => ref.invalidate(dashboardProvider),
          data: (data) => RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(dashboardProvider);
              await ref.read(dashboardProvider.future);
            },
            child: ListView(
              padding: pagePadding(context),
              children: [
                _BalanceHero(data: data),
                const SizedBox(height: 14),
                _QuickActionsRow(data: data),
                const _QuickSpendsRow(),
                SectionTitle(
                  title: 'Overview',
                  subtitle: 'Recalculated from every ledger entry',
                  padding: const EdgeInsets.fromLTRB(2, 24, 2, 12),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _MetricCard(
                        label: 'Total sent',
                        value: data.totalSentPaise,
                        icon: Icons.north_east_rounded,
                        color: AppColors.negative(context),
                        caption:
                            '${Money.count(data.transactionCount)} entries',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricCard(
                        label: 'Total received',
                        value: data.totalReceivedPaise,
                        icon: Icons.south_west_rounded,
                        color: AppColors.positive(context),
                        caption: data.entityCount == 1
                            ? '1 entity'
                            : '${Money.count(data.entityCount)} entities',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _MetricCard(
                        label: 'People',
                        valueText: Money.count(data.peopleCount),
                        icon: Icons.person_rounded,
                        color: AppColors.emerald,
                        caption: 'Active accounts',
                        isMoney: false,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _MetricCard(
                        label: 'Businesses',
                        valueText: Money.count(data.businessCount),
                        icon: Icons.storefront_rounded,
                        color: AppColors.gold,
                        caption: 'Active accounts',
                        isMoney: false,
                      ),
                    ),
                  ],
                ),
                SectionTitle(
                  title: 'Recovery & overdue',
                  subtitle: 'Receivables to get back and payables to repay (allocation-aware)',
                  actionLabel: data.overdueSummary == null ? null : 'Manage',
                  onAction: data.overdueSummary == null
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const OverdueScreen(),
                          ),
                        ),
                ),
                _OverdueSummarySection(data: data),
                SectionTitle(
                  title: 'Recent transactions',
                  subtitle: 'Your latest money movements',
                  actionLabel: data.recentTransactions.isEmpty
                      ? null
                      : 'See all',
                  onAction: data.recentTransactions.isEmpty
                      ? null
                      : () => ref.read(selectedTabProvider.notifier).select(2),
                ),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: data.recentTransactions.isEmpty
                      ? EmptyState(
                          compact: true,
                          icon: Icons.swap_horiz_rounded,
                          title: 'No transactions yet',
                          message:
                              'Record your first send or receive to start '
                              'building your ledger.',
                          actionLabel: 'Send money',
                          onAction: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const TransactionFormScreen(
                                initialType: TransactionType.send,
                              ),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            for (
                              var i = 0;
                              i < data.recentTransactions.length;
                              i++
                            ) ...[
                              TransactionTile(
                                transaction: data.recentTransactions[i],
                                onTap: () => _openTransaction(
                                  context,
                                  data.recentTransactions[i],
                                ),
                              ),
                              if (i < data.recentTransactions.length - 1)
                                Divider(
                                  height: 1,
                                  indent: 68,
                                  color: AppColors.lineColor(context),
                                ),
                            ],
                          ],
                        ),
                ),
                if (data.pendingReminders > 0) ...[
                  const SizedBox(height: 12),
                  _ReminderCallout(count: data.pendingReminders),
                ],
                SectionTitle(
                  title: 'Send vs receive',
                  subtitle: 'Last ${AppConstants.chartMonthCount} months',
                ),
                AppCard(child: MonthlySendReceiveChart(points: data.monthly)),
                const SectionTitle(
                  title: 'Activity',
                  subtitle: 'Transactions over the last 14 days',
                ),
                AppCard(child: DailyActivityChart(points: data.activity)),
                const SectionTitle(
                  title: 'Payment modes',
                  subtitle: 'How money moves across your ledger',
                ),
                AppCard(child: PaymentModeDonut(modes: data.paymentModes)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

void _openTransaction(BuildContext context, LedgerTransaction transaction) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => TransactionDetailScreen(transactionId: transaction.id),
    ),
  );
}

void showQuickActionsSheet(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Quick actions',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            _SheetAction(
              icon: Icons.south_west_rounded,
              title: 'Receive money',
              subtitle: 'Record money you got from someone',
              color: AppColors.positive(sheetContext),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TransactionFormScreen(
                      initialType: TransactionType.receive,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            _SheetAction(
              icon: Icons.north_east_rounded,
              title: 'Send money',
              subtitle: 'Record money you paid to someone',
              color: AppColors.negative(sheetContext),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const TransactionFormScreen(
                      initialType: TransactionType.send,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            _SheetAction(
              icon: Icons.person_add_alt_1_rounded,
              title: 'Add entity',
              subtitle: 'Create a person or business account',
              color: AppColors.emerald,
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const EntityFormScreen()),
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class _BalanceHero extends StatelessWidget {
  const _BalanceHero({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final net = data.netOutstandingPaise;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.emeraldDeep.withValues(alpha: 0.24),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            right: -34,
            top: -34,
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Positioned(
            right: 18,
            bottom: -46,
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_rounded,
                    size: 15,
                    color: Colors.white.withValues(alpha: 0.75),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'NET OUTSTANDING',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.75),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      net > 0
                          ? 'Net to get'
                          : net < 0
                          ? 'Net to give'
                          : 'Settled',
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
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Money.format(net.abs()),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.6,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                net == 0
                    ? 'Every account is settled.'
                    : net > 0
                    ? 'Across ${data.entityCount} accounts, you should receive this.'
                    : 'Across ${data.entityCount} accounts, you should pay this.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 16),
              Container(height: 1, color: Colors.white.withValues(alpha: 0.16)),
              const SizedBox(height: 13),
              Row(
                children: [
                  Expanded(
                    child: _HeroSplit(
                      icon: Icons.south_west_rounded,
                      label: 'Net to get',
                      amount: data.totalToGetPaise,
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 34,
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _HeroSplit(
                      icon: Icons.north_east_rounded,
                      label: 'Net to give',
                      amount: data.totalToGivePaise,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroSplit extends StatelessWidget {
  const _HeroSplit({
    required this.icon,
    required this.label,
    required this.amount,
  });

  final IconData icon;
  final String label;
  final int amount;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: Colors.white.withValues(alpha: 0.8)),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.68),
                fontSize: 10.5,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              Money.format(amount),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _QuickActionsRow extends ConsumerWidget {
  const _QuickActionsRow({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        Expanded(
          child: _QuickAction(
            icon: Icons.north_east_rounded,
            label: 'Send',
            color: AppColors.negative(context),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const TransactionFormScreen(
                  initialType: TransactionType.send,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _QuickAction(
            icon: Icons.south_west_rounded,
            label: 'Receive',
            color: AppColors.positive(context),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const TransactionFormScreen(
                  initialType: TransactionType.receive,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _QuickAction(
            icon: Icons.bolt_rounded,
            label: 'Quick',
            color: AppColors.emerald,
            onTap: () async {
              final general = await ref
                  .read(entityRepositoryProvider)
                  .getOrCreateGeneralEntity();
              if (!context.mounted) return;
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TransactionFormScreen(
                    initialType: TransactionType.send,
                    initialEntityId: general.id,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _QuickAction(
            icon: Icons.person_add_alt_1_rounded,
            label: 'Add entity',
            color: AppColors.gold,
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const EntityFormScreen())),
          ),
        ),
      ],
    );
  }
}

/// Everyday small-spend tiles (Lunch, Shoes, …). Tapping one opens the
/// transaction form prefilled against the built-in General entity — no
/// contact needs to be created for small buys.
class _QuickSpendsRow extends ConsumerWidget {
  const _QuickSpendsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          title: 'Quick spends',
          subtitle: 'Small buys — no entity needed',
          padding: EdgeInsets.fromLTRB(2, 18, 2, 10),
        ),
        SizedBox(
          height: 92,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: quickSpendPresets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final preset = quickSpendPresets[index];
              return SizedBox(
                width: 86,
                child: _QuickAction(
                  icon: preset.icon,
                  label: preset.label,
                  color: AppColors.emerald,
                  onTap: () => _openPreset(context, ref, preset),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openPreset(
    BuildContext context,
    WidgetRef ref,
    QuickSpendPreset preset,
  ) async {
    final general = await ref
        .read(entityRepositoryProvider)
        .getOrCreateGeneralEntity();
    final generalId = general.id;
    if (generalId == null || !context.mounted) return;

    // Reuse the most recent amount for this description so repeats like a
    // daily lunch take just a tap and a save.
    int? lastAmountPaise;
    final recent = await ref
        .read(transactionRepositoryProvider)
        .query(
          TransactionFilter(entityId: generalId, sort: TransactionSort.newest),
          limit: 50,
        );
    for (final transaction in recent) {
      if ((transaction.description ?? '').trim().toLowerCase() ==
          preset.description.toLowerCase()) {
        lastAmountPaise = transaction.amountPaise;
        break;
      }
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          draft: preset.draftFor(
            generalEntityId: generalId,
            lastAmountPaise: lastAmountPaise,
          ),
        ),
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      radius: 18,
      child: Column(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    this.value,
    this.valueText,
    required this.icon,
    required this.color,
    required this.caption,
    this.isMoney = true,
  });

  final String label;
  final int? value;
  final String? valueText;
  final IconData icon;
  final Color color;
  final String caption;
  final bool isMoney;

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
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: color, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.muted(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              isMoney ? Money.format(value ?? 0) : (valueText ?? ''),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            caption,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: AppColors.muted(context), fontSize: 10),
          ),
        ],
      ),
    );
  }
}

class _OverdueSummarySection extends StatelessWidget {
  const _OverdueSummarySection({required this.data});

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final summary = data.overdueSummary;
    if (summary == null || summary.exposures.isEmpty) {
      return AppCard(
        child: EmptyState(
          compact: true,
          icon: Icons.verified_rounded,
          title: 'No outstanding obligations',
          message:
              'Recoverable sends waiting to be returned and borrowed '
              'money waiting to be repaid will appear here.',
        ),
      );
    }

    final oldest = summary.oldestOverdue;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                label: 'Receivable overdue',
                value: data.totalOverduePaise,
                icon: Icons.warning_amber_rounded,
                color: AppColors.danger,
                caption:
                    '${data.overdueTransactionCount} transactions · '
                    '${data.overdueEntityCount} entities',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'Receivable',
                value: data.totalRecoverableOutstandingPaise,
                icon: Icons.account_balance_wallet_outlined,
                color: AppColors.emerald,
                caption: '${Money.format(data.upcomingDuePaise)} due ahead',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                label: 'Payable overdue',
                value: data.totalPayableOverduePaise,
                icon: Icons.warning_amber_rounded,
                color: AppColors.danger,
                caption:
                    '${data.payableOverdueTransactionCount} transactions · '
                    '${data.payableOverdueEntityCount} entities',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricCard(
                label: 'Payable',
                value: data.totalPayableOutstandingPaise,
                icon: Icons.account_balance_outlined,
                color: AppColors.gold,
                caption:
                    '${Money.format(data.payableUpcomingDuePaise)} due ahead',
              ),
            ),
          ],
        ),
        if (oldest != null) ...[
          const SizedBox(height: 10),
          AppCard(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    TransactionDetailScreen(transactionId: oldest.id),
              ),
            ),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.history_rounded,
                    color: AppColors.danger,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Oldest overdue (${oldest.direction.label}): '
                        '${oldest.entityName}',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${oldest.daysOverdue} days · '
                        '${Money.format(oldest.outstandingPaise)}',
                        style: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(color: AppColors.muted(context)),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ],
        if (summary.passedExpectedReturns.isNotEmpty) ...[
          const SizedBox(height: 10),
          InfoBanner(
            icon: Icons.event_busy_outlined,
            message:
                '${summary.passedExpectedReturns.length} expected return '
                'date${summary.passedExpectedReturns.length == 1 ? '' : 's'} '
                'passed. Review the overdue list.',
            color: AppColors.warning,
          ),
        ],
        if (summary.creditLimitWarnings.isNotEmpty) ...[
          const SizedBox(height: 10),
          InfoBanner(
            icon: Icons.credit_card_off_outlined,
            message:
                '${summary.creditLimitWarnings.length} entity limit'
                '${summary.creditLimitWarnings.length == 1 ? '' : 's'} exceeded '
                '(warning only).',
            color: AppColors.warning,
          ),
        ],
      ],
    );
  }
}

class _ReminderCallout extends StatelessWidget {
  const _ReminderCallout({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const RemindersScreen())),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.notifications_active_rounded,
              color: AppColors.warning,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 1
                      ? '1 payment reminder is pending'
                      : '$count payment reminders are pending',
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  'Reminders never change your ledger balance.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.muted(context)),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted(context)),
        ],
      ),
    );
  }
}

class _RemindersAction extends ConsumerWidget {
  const _RemindersAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(pendingReminderCountProvider).value ?? 0;
    return Stack(
      alignment: Alignment.topRight,
      children: [
        IconButton(
          tooltip: 'Reminders',
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const RemindersScreen())),
          icon: const Icon(Icons.notifications_none_rounded),
        ),
        if (count > 0)
          Positioned(
            top: 8,
            right: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              constraints: const BoxConstraints(minWidth: 15),
              decoration: BoxDecoration(
                color: AppColors.negative(context),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                count > 9 ? '9+' : '$count',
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
    );
  }
}

class _GlobalSearchAction extends StatelessWidget {
  const _GlobalSearchAction();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Search NAMU',
      onPressed: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const GlobalSearchScreen())),
      icon: const Icon(Icons.search_rounded),
    );
  }
}

class _SettingsAction extends StatelessWidget {
  const _SettingsAction();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Settings',
      onPressed: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
      icon: const Icon(Icons.settings_outlined),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.lineColor(context)),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: AppColors.muted(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kept public so other screens can reuse the entity-navigation helper.
void openEntity(BuildContext context, EntityLedger ledger) {
  final id = ledger.entity.id;
  if (id == null) return;
  Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => EntityDetailScreen(entityId: id)));
}
