import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/csv_service.dart';
import '../../../core/services/excel_export_service.dart';
import '../../../core/services/pdf_export_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/overdue.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/export_sheet.dart';
import '../../../shared/widgets/ledger_tiles.dart';
import '../../reminders/presentation/reminder_form_screen.dart';
import '../../transactions/presentation/transaction_detail_screen.dart';
import '../../transactions/presentation/transaction_form_screen.dart';
import '../data/entity_repository.dart';
import 'entity_form_screen.dart';

/// Inclusive date-range filter used by custom-period statements. Null bounds
/// leave that side open; both null returns the list unchanged.
List<LedgerTransaction> filterTransactionsByPeriod(
  List<LedgerTransaction> transactions,
  DateTime? start,
  DateTime? end,
) {
  if (start == null && end == null) return transactions;
  final from = start == null ? null : AppDate.dateOnly(start);
  final to = end == null ? null : AppDate.dateOnly(end);
  return transactions
      .where((transaction) {
        final date = AppDate.dateOnly(transaction.date);
        if (from != null && date.isBefore(from)) return false;
        if (to != null && date.isAfter(to)) return false;
        return true;
      })
      .toList(growable: false);
}

class EntityDetailScreen extends ConsumerStatefulWidget {
  const EntityDetailScreen({super.key, required this.entityId});

  final int entityId;

  @override
  ConsumerState<EntityDetailScreen> createState() => _EntityDetailScreenState();
}

class _EntityDetailScreenState extends ConsumerState<EntityDetailScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final ledgerValue = ref.watch(entityLedgerProvider(widget.entityId));

    return AsyncView<EntityLedger?>(
      value: ledgerValue,
      onRetry: () => ref.invalidate(entityLedgerProvider(widget.entityId)),
      data: (ledger) {
        if (ledger == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Entity')),
            body: const EmptyState(
              icon: Icons.person_off_rounded,
              title: 'Entity not found',
              message: 'This account may have been removed.',
            ),
          );
        }
        return _buildScaffold(ledger);
      },
    );
  }

  Widget _buildScaffold(EntityLedger ledger) {
    final entity = ledger.entity;
    final archived = entity.isArchived;

    return Scaffold(
      appBar: AppBar(
        title: Text(entity.displayName),
        actions: [
          PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: 'Entity actions',
            onSelected: (value) => _onMenu(value, ledger),
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'edit',
                child: _MenuRow(
                  icon: Icons.edit_outlined,
                  label: 'Edit details',
                ),
              ),
              const PopupMenuItem(
                value: 'excel',
                child: _MenuRow(
                  icon: Icons.grid_on_rounded,
                  label: 'Export Excel',
                ),
              ),
              const PopupMenuItem(
                value: 'pdf',
                child: _MenuRow(
                  icon: Icons.picture_as_pdf_outlined,
                  label: 'Export PDF statement',
                ),
              ),
              const PopupMenuItem(
                value: 'csv',
                child: _MenuRow(
                  icon: Icons.table_view_outlined,
                  label: 'Export CSV',
                ),
              ),
              const PopupMenuItem(
                value: 'merge',
                child: _MenuRow(
                  icon: Icons.merge_rounded,
                  label: 'Merge duplicate…',
                ),
              ),
              PopupMenuItem(
                value: archived ? 'restore' : 'archive',
                child: _MenuRow(
                  icon: archived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  label: archived ? 'Restore entity' : 'Archive entity',
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'delete',
                child: _MenuRow(
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete entity',
                  destructive: true,
                ),
              ),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(entityLedgerProvider(widget.entityId));
            ref.invalidate(entityTransactionsProvider(widget.entityId));
            await ref.read(entityLedgerProvider(widget.entityId).future);
          },
          child: ListView(
            padding: pagePadding(context),
            children: [
              _EntityHero(ledger: ledger),
              const SizedBox(height: 14),
              _ActionRow(
                onSend: archived
                    ? null
                    : () => _openForm(ledger, TransactionType.send),
                onReceive: archived
                    ? null
                    : () => _openForm(ledger, TransactionType.receive),
                onRemind: archived ? null : () => _openReminder(ledger),
              ),
              const SectionTitle(title: 'Contact & notes'),
              AppCard(
                child: Column(
                  children: [
                    if (entity.groupName != null)
                      DetailRow(
                        label: 'Group',
                        icon: Icons.group_outlined,
                        value: entity.groupName!,
                      ),
                    if (entity.allPhones.isEmpty)
                      const DetailRow(
                        label: 'Phone',
                        icon: Icons.phone_outlined,
                        value: 'Not provided',
                      )
                    else
                      for (var i = 0; i < entity.allPhones.length; i++)
                        DetailRow(
                          label: i == 0 ? 'Phone' : 'Phone ${i + 1}',
                          icon: Icons.phone_outlined,
                          value: entity.allPhones[i],
                        ),
                    DetailRow(
                      label: 'Email',
                      icon: Icons.mail_outline_rounded,
                      value: entity.email?.trim().isNotEmpty == true
                          ? entity.email!
                          : 'Not provided',
                    ),
                    DetailRow(
                      label: 'Address',
                      icon: Icons.location_on_outlined,
                      value: entity.address?.trim().isNotEmpty == true
                          ? entity.address!
                          : 'Not provided',
                    ),
                    DetailRow(
                      label: 'Notes',
                      icon: Icons.notes_rounded,
                      value: entity.notes?.trim().isNotEmpty == true
                          ? entity.notes!
                          : 'No notes',
                    ),
                    if (entity.hasOpeningBalance)
                      DetailRow(
                        label: 'Opening',
                        icon: Icons.flag_outlined,
                        value:
                            '${Money.format(entity.openingBalancePaise)} '
                            '(${entity.openingBalanceType.shortLabel})',
                      ),
                    DetailRow(
                      label: 'Created',
                      icon: Icons.event_outlined,
                      value: entity.createdDateLabel,
                    ),
                    if (entity.hasCreator)
                      DetailRow(
                        label: 'Added by',
                        icon: Icons.person_outline_rounded,
                        value: entity.createdBy!.trim(),
                      ),
                  ],
                ),
              ),
              const SectionTitle(
                title: 'Outstanding & overdue',
                subtitle: 'Only recoverable sends still owed to you',
              ),
              _RecoverySection(entityId: widget.entityId, entity: entity),
              const SectionTitle(
                title: 'Transaction history',
                subtitle: 'Every entry recalculates the balance instantly',
              ),
              _HistorySection(entityId: widget.entityId, ledger: ledger),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onMenu(String value, EntityLedger ledger) async {
    switch (value) {
      case 'edit':
        if (_busy) return;
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => EntityFormScreen(entity: ledger.entity),
          ),
        );
        break;
      case 'excel':
        await _exportExcel(ledger);
        break;
      case 'pdf':
        await _exportPdf(ledger);
        break;
      case 'csv':
        await _exportCsv(ledger);
        break;
      case 'merge':
        await _mergeDuplicate(ledger);
        break;
      case 'archive':
        await _setArchived(ledger, true);
        break;
      case 'restore':
        await _setArchived(ledger, false);
        break;
      case 'delete':
        await _delete(ledger);
        break;
    }
  }

  Future<void> _openForm(EntityLedger ledger, TransactionType type) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          initialType: type,
          initialEntityId: ledger.entity.id,
        ),
      ),
    );
  }

  Future<void> _openReminder(EntityLedger ledger) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReminderFormScreen(
          entityId: ledger.entity.id!,
          entityName: ledger.entity.displayName,
        ),
      ),
    );
  }

  Future<void> _setArchived(EntityLedger ledger, bool archived) async {
    final id = ledger.entity.id;
    if (id == null) return;
    setState(() => _busy = true);
    try {
      await ref.read(entityRepositoryProvider).setArchived(id, archived);
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(
        context,
        archived
            ? 'Entity archived. Its history is preserved.'
            : 'Entity restored.',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not update: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(EntityLedger ledger) async {
    final id = ledger.entity.id;
    if (id == null) return;
    final hasHistory = ledger.transactionCount > 0;
    final confirmed = await showConfirmDialog(
      context,
      title: hasHistory ? 'Archive entity?' : 'Delete entity?',
      message: hasHistory
          ? 'This entity has ${ledger.transactionCount} '
                '${ledger.transactionCount == 1 ? 'transaction' : 'transactions'}. '
                'To protect your financial history it will be archived instead '
                'of erased. Archived balances still count in outstanding totals.'
          : 'This entity has no transactions, so it can be removed '
                'permanently. This cannot be undone.',
      confirmLabel: hasHistory ? 'Archive' : 'Delete',
      destructive: !hasHistory,
      icon: hasHistory ? Icons.archive_outlined : Icons.delete_outline_rounded,
    );
    if (!confirmed) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(entityRepositoryProvider)
          .deleteOrArchive(id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      if (result == EntityDeleteResult.deleted) {
        showAppSnackBar(context, 'Entity deleted.');
        Navigator.of(context).pop();
      } else {
        showAppSnackBar(
          context,
          'Entity archived. All transaction history was kept.',
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not delete: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<LedgerTransaction>> _loadTransactions() {
    return ref.read(entityTransactionsProvider(widget.entityId).future);
  }

  Future<({DateTime? start, DateTime? end, String? label})?>
  _pickStatementPeriod() async {
    final today = AppDate.dateOnly(DateTime.now());
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Statement period')),
            ListTile(
              leading: const Icon(Icons.all_inclusive_rounded),
              title: const Text('All time'),
              onTap: () => Navigator.pop(context, 'all'),
            ),
            ListTile(
              leading: const Icon(Icons.calendar_month_outlined),
              title: const Text('Last 30 days'),
              onTap: () => Navigator.pop(context, 'last30'),
            ),
            ListTile(
              leading: const Icon(Icons.event_outlined),
              title: const Text('This month'),
              onTap: () => Navigator.pop(context, 'month'),
            ),
            ListTile(
              leading: const Icon(Icons.date_range_rounded),
              title: const Text('Custom range…'),
              onTap: () => Navigator.pop(context, 'custom'),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (choice == null) return null;
    switch (choice) {
      case 'all':
        return (start: null, end: null, label: null);
      case 'last30':
        final start = today.subtract(const Duration(days: 29));
        return (
          start: start,
          end: today,
          label:
              'Last 30 days (${AppDate.displayDate(start)} – '
              '${AppDate.displayDate(today)})',
        );
      case 'month':
        final start = DateTime(today.year, today.month, 1);
        final end = DateTime(today.year, today.month + 1, 0);
        return (
          start: start,
          end: end,
          label:
              'This month (${AppDate.displayDate(start)} – '
              '${AppDate.displayDate(end)})',
        );
      default:
        final range = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2000),
          lastDate: DateTime(today.year + 2, 12, 31),
          initialDateRange: DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          ),
          helpText: 'Statement date range',
        );
        if (range == null) return null;
        return (
          start: range.start,
          end: range.end,
          label:
              '${AppDate.displayDate(range.start)} – '
              '${AppDate.displayDate(range.end)}',
        );
    }
  }

  Future<void> _exportExcel(EntityLedger ledger) async {
    if (_busy) return;
    final period = await _pickStatementPeriod();
    if (period == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final all = await _loadTransactions();
      final transactions = filterTransactionsByPeriod(
        all,
        period.start,
        period.end,
      );
      final bytes = ExcelExportService.buildEntityWorkbook(
        ledger: ledger,
        transactions: transactions,
        periodLabel: period.label,
      );
      if (!mounted) return;
      await showExportOptions(
        context,
        bytes: bytes,
        fileName: ExcelExportService.entityFileName(ledger.entity.displayName),
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        title: 'Entity Excel statement',
        subtitle:
            '${ledger.entity.displayName} · ${transactions.length} entries'
            '${period.label == null ? '' : ' · ${period.label}'}',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Export failed: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPdf(EntityLedger ledger) async {
    if (_busy) return;
    final period = await _pickStatementPeriod();
    if (period == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final all = await _loadTransactions();
      final transactions = filterTransactionsByPeriod(
        all,
        period.start,
        period.end,
      );
      final bytes = await PdfExportService.buildEntityPdf(
        ledger: ledger,
        transactions: transactions,
        periodLabel: period.label,
      );
      if (!mounted) return;
      await showExportOptions(
        context,
        bytes: bytes,
        fileName: 'NAMU_${_safeName(ledger.entity.displayName)}_statement.pdf',
        mimeType: 'application/pdf',
        title: 'Entity PDF statement',
        subtitle:
            '${ledger.entity.displayName} · ${transactions.length} entries'
            '${period.label == null ? '' : ' · ${period.label}'}',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'PDF failed: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportCsv(EntityLedger ledger) async {
    if (_busy) return;
    final period = await _pickStatementPeriod();
    if (period == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final all = await _loadTransactions();
      final transactions = filterTransactionsByPeriod(
        all,
        period.start,
        period.end,
      );
      final csv = CsvService.transactionsToCsv(transactions);
      if (!mounted) return;
      await showExportOptions(
        context,
        bytes: Uint8List.fromList(utf8.encode(csv)),
        fileName: 'NAMU_${_safeName(ledger.entity.displayName)}_statement.csv',
        mimeType: 'text/csv',
        title: 'Entity CSV export',
        subtitle:
            '${ledger.entity.displayName} · ${transactions.length} entries'
            '${period.label == null ? '' : ' · ${period.label}'}',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'CSV export failed: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _mergeDuplicate(EntityLedger source) async {
    if (_busy) return;
    final sourceId = source.entity.id;
    if (sourceId == null) return;
    final candidates = await ref.read(allEntityLedgersProvider.future);
    if (!mounted) return;
    final others = candidates
        .where((l) => l.entity.id != sourceId && !l.entity.isArchived)
        .toList();
    if (others.isEmpty) {
      showAppSnackBar(context, 'No other entity to merge into.', error: true);
      return;
    }
    final target = await showModalBottomSheet<EntityLedger>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('Merge into which entity?'),
              subtitle: Text(
                'All entries move there. This entity is then removed.',
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final candidate in others)
                    ListTile(
                      leading: const Icon(Icons.person_outline_rounded),
                      title: Text(candidate.entity.displayName),
                      subtitle: Text('${candidate.transactionCount} entries'),
                      onTap: () => Navigator.pop(context, candidate),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final targetId = target?.entity.id;
    if (target == null || targetId == null || !mounted) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Merge "${source.entity.displayName}"?',
      message:
          'Every entry of "${source.entity.displayName}" will move to '
          '"${target.entity.displayName}", unique phone numbers will be '
          'kept, and "${source.entity.displayName}" will be removed. '
          'The target balance and opening balance stay as they are. '
          'This cannot be undone.',
      confirmLabel: 'Merge entities',
      destructive: true,
      icon: Icons.merge_rounded,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(entityRepositoryProvider)
          .mergeEntities(sourceId: sourceId, targetId: targetId);
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(context, 'Merged into "${target.entity.displayName}".');
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not merge: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _safeName(String value) {
    return value
        .trim()
        .replaceAll(RegExp(r'[<>:"/\\|?*\s]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
  }
}

class _EntityHero extends StatelessWidget {
  const _EntityHero({required this.ledger});

  final EntityLedger ledger;

  @override
  Widget build(BuildContext context) {
    final entity = ledger.entity;
    final statusColor = switch (ledger.status) {
      BalanceStatus.toGet => AppColors.positive(context),
      BalanceStatus.toGive => AppColors.negative(context),
      BalanceStatus.settled => AppColors.muted(context),
    };
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.emeraldDeep.withValues(alpha: 0.2),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              EntityAvatar(
                name: entity.displayName,
                type: entity.type,
                size: 56,
                archived: entity.isArchived,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          entity.type.label,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 11.5,
                          ),
                        ),
                        Text(
                          ' · ',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                          ),
                        ),
                        Text(
                          '${ledger.transactionCount} '
                          '${ledger.transactionCount == 1 ? 'entry' : 'entries'}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 11.5,
                          ),
                        ),
                        if (entity.isArchived) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'ARCHIVED',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 8,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ledger.status.label.toUpperCase(),
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 5),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Money.format(ledger.outstandingPaise.abs()),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _HeroStat(
                        label: 'Sent',
                        value: Money.format(ledger.totalSentPaise),
                        icon: Icons.north_east_rounded,
                        color: const Color(0xFFF0957E),
                      ),
                    ),
                    Expanded(
                      child: _HeroStat(
                        label: 'Received',
                        value: Money.format(ledger.totalReceivedPaise),
                        icon: Icons.south_west_rounded,
                        color: const Color(0xFF8AE8C6),
                      ),
                    ),
                    Expanded(
                      child: _HeroStat(
                        label: 'Opening',
                        value: entity.hasOpeningBalance
                            ? Money.format(entity.openingBalancePaise)
                            : '—',
                        icon: Icons.flag_outlined,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Recoverable due: '
                  '${Money.format(ledger.recoverableOutstandingPaise.abs())}'
                  '  •  Payable due: '
                  '${Money.format(ledger.payableOutstandingPaise)}'
                  '  •  Unlinked receipts: '
                  '${Money.format(ledger.unallocatedReceivedPaise)}'
                  '  •  Gifts/expenses: '
                  '${Money.format(ledger.nonRecoverableSentPaise)}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.72),
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                statusColor == AppColors.muted(context)
                    ? Icons.check_circle_rounded
                    : Icons.info_outline_rounded,
                size: 13,
                color: Colors.white.withValues(alpha: 0.65),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Net position: opening + recoverable sent − received. '
                  'Recoverable due only changes when a repayment is linked.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.6),
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 5),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 9.5,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.onSend,
    required this.onReceive,
    required this.onRemind,
  });

  final VoidCallback? onSend;
  final VoidCallback? onReceive;
  final VoidCallback? onRemind;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _Action(
            icon: Icons.north_east_rounded,
            label: 'Send',
            color: AppColors.negative(context),
            onTap: onSend,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _Action(
            icon: Icons.south_west_rounded,
            label: 'Receive',
            color: AppColors.positive(context),
            onTap: onReceive,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _Action(
            icon: Icons.notifications_active_outlined,
            label: 'Remind',
            color: AppColors.warning,
            onTap: onRemind,
          ),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Column(
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(height: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecoverySection extends ConsumerWidget {
  const _RecoverySection({required this.entityId, required this.entity});

  final int entityId;
  final LedgerEntity entity;

  void _openTransaction(BuildContext context, RecoverableExposure exposure) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(transactionId: exposure.id),
      ),
    );
  }

  void _openRepayment(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          initialType: TransactionType.receive,
          initialEntityId: entity.id,
        ),
      ),
    );
  }

  void _openRepaymentSent(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          initialType: TransactionType.send,
          initialEntityId: entity.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(entityOverdueProvider(entityId));
    return value.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
      ),
      error: (error, stack) => InfoBanner(
        icon: Icons.error_outline_rounded,
        message: 'Could not load overdue details: $error',
        color: Theme.of(context).colorScheme.error,
      ),
      data: (overdue) {
        if (overdue == null || overdue.exposures.isEmpty) {
          return AppCard(
            child: EmptyState(
              compact: true,
              icon: Icons.check_circle_outline_rounded,
              title: 'Nothing outstanding',
              message: 'No lending or borrowing is currently outstanding.',
            ),
          );
        }
        final limit = overdue.creditLimitStatus;
        final receivableItems = overdue.receivableExposures;
        final payableItems = overdue.payableExposures;
        final originalPaise = receivableItems.fold<int>(
          0,
          (sum, item) => sum + item.originalPaise,
        );
        final repaidPaise = receivableItems.fold<int>(
          0,
          (sum, item) => sum + item.allocatedPaise,
        );
        final payableOriginalPaise = payableItems.fold<int>(
          0,
          (sum, item) => sum + item.originalPaise,
        );
        final payableRepaidPaise = payableItems.fold<int>(
          0,
          (sum, item) => sum + item.allocatedPaise,
        );
        final oldest = overdue.exposures.toList()
          ..sort((a, b) => b.daysOverdue.compareTo(a.daysOverdue));
        final upcomingReturns = overdue.upcomingExpectedReturns;
        final passedReturns =
            overdue.exposures
                .where((item) => item.expectedReturnPassed)
                .toList()
              ..sort(
                (a, b) => b.daysPastExpectedReturn.compareTo(
                  a.daysPastExpectedReturn,
                ),
              );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (limit.isExceeded)
              InfoBanner(
                icon: Icons.credit_card_off_outlined,
                message:
                    'Credit limit exceeded by '
                    '${Money.format(limit.exceededPaise)}. '
                    'This is a warning only — you can still record transactions.',
                color: AppColors.warning,
              ),
            if (passedReturns.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: InfoBanner(
                  icon: Icons.event_busy_outlined,
                  message:
                      '${passedReturns.first.expectedReturnLabel}. '
                      'Review the due date if the return is still expected.',
                  color: AppColors.warning,
                ),
              ),
            if (upcomingReturns.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: InfoBanner(
                  icon: Icons.event_available_outlined,
                  message:
                      'Next expected return: '
                      '${upcomingReturns.first.expectedReturnLabel}. '
                      'No transaction is created automatically.',
                  color: AppColors.emerald,
                ),
              ),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                children: [
                  DetailRow(
                    label: 'Original recoverable',
                    icon: Icons.send_rounded,
                    value: Money.format(originalPaise),
                  ),
                  DetailRow(
                    label: 'Total repaid',
                    icon: Icons.south_west_rounded,
                    value: Money.format(repaidPaise),
                    valueColor: AppColors.positive(context),
                  ),
                  DetailRow(
                    label: 'Remaining receivable',
                    icon: Icons.account_balance_wallet_outlined,
                    value: Money.format(overdue.receivableOutstandingPaise),
                    valueColor: AppColors.positive(context),
                  ),
                  if (payableItems.isNotEmpty) ...[
                    DetailRow(
                      label: 'Original borrowed',
                      icon: Icons.account_balance_outlined,
                      value: Money.format(payableOriginalPaise),
                    ),
                    DetailRow(
                      label: 'Borrowing repaid',
                      icon: Icons.north_east_rounded,
                      value: Money.format(payableRepaidPaise),
                      valueColor: AppColors.positive(context),
                    ),
                    DetailRow(
                      label: 'Remaining payable',
                      icon: Icons.schedule_rounded,
                      value: Money.format(overdue.payableOutstandingPaise),
                      valueColor: AppColors.negative(context),
                    ),
                  ],
                  DetailRow(
                    label: 'Overdue',
                    icon: Icons.warning_amber_rounded,
                    value:
                        '${Money.format(overdue.overduePaise)} · '
                        '${overdue.overdueCount} entries',
                    valueColor: overdue.overduePaise > 0
                        ? AppColors.danger
                        : AppColors.muted(context),
                  ),
                  DetailRow(
                    label: 'Upcoming due',
                    icon: Icons.schedule_rounded,
                    value: Money.format(overdue.upcomingDuePaise),
                  ),
                  DetailRow(
                    label: 'Credit limit',
                    icon: Icons.credit_card_outlined,
                    value: entity.creditLimitPaise == null
                        ? 'Not set'
                        : Money.format(entity.creditLimitPaise!),
                  ),
                  if (limit.hasLimit) ...[
                    DetailRow(
                      label: 'Available',
                      icon: Icons.check_circle_outline_rounded,
                      value: Money.format(limit.availablePaise),
                      valueColor: limit.isExceeded
                          ? AppColors.danger
                          : AppColors.positive(context),
                    ),
                    if (limit.isExceeded)
                      DetailRow(
                        label: 'Exceeded by',
                        icon: Icons.error_outline_rounded,
                        value: Money.format(limit.exceededPaise),
                        valueColor: AppColors.danger,
                      ),
                  ],
                  DetailRow(
                    label: 'Oldest overdue',
                    icon: Icons.history_rounded,
                    value: oldest.first.isOverdue
                        ? '${oldest.first.daysOverdue} days · '
                              '${AppDate.displayDate(oldest.first.effectiveDueDate!)}'
                        : 'None',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aging breakdown',
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  AgingBucketsChart(summary: overdue.aging),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Column(
                children: [
                  for (var i = 0; i < overdue.exposures.length; i++) ...[
                    _ExposureRow(
                      exposure: overdue.exposures[i],
                      onTap: () =>
                          _openTransaction(context, overdue.exposures[i]),
                    ),
                    if (i < overdue.exposures.length - 1)
                      Divider(
                        height: 1,
                        indent: 16,
                        color: AppColors.lineColor(context),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _openRepayment(context),
                    icon: const Icon(Icons.south_west_rounded, size: 18),
                    label: const Text('Repayment received'),
                  ),
                ),
                if (payableItems.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _openRepaymentSent(context),
                      icon: const Icon(Icons.north_east_rounded, size: 18),
                      label: const Text('Repayment sent'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ExposureRow extends StatelessWidget {
  const _ExposureRow({required this.exposure, required this.onTap});

  final RecoverableExposure exposure;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = exposure.isOverdue ? AppColors.danger : AppColors.emerald;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: Icon(
        exposure.isOverdue
            ? Icons.warning_amber_rounded
            : Icons.schedule_rounded,
        color: color,
        size: 20,
      ),
      title: Text(
        Money.format(exposure.outstandingPaise),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        exposure.effectiveDueDate == null
            ? '${exposure.direction.shortLabel} · No due date'
            : '${exposure.direction.shortLabel} · '
                  'Due ${AppDate.displayDate(exposure.effectiveDueDate!)} · '
                  '${exposure.dueLabel}',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: exposure.isOverdue ? color : AppColors.muted(context),
        ),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );
  }
}

class _HistorySection extends ConsumerWidget {
  const _HistorySection({required this.entityId, required this.ledger});

  final int entityId;
  final EntityLedger ledger;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(entityTransactionsProvider(entityId));
    return value.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
      ),
      error: (error, stack) => InfoBanner(
        icon: Icons.error_outline_rounded,
        message: 'Could not load transactions: $error',
        color: Theme.of(context).colorScheme.error,
      ),
      data: (transactions) {
        if (transactions.isEmpty) {
          return EmptyState(
            compact: true,
            icon: Icons.receipt_long_outlined,
            title: 'No transactions yet',
            message: ledger.entity.isArchived
                ? 'This entity is archived and has no recorded entries.'
                : 'Use Send or Receive above to record the first entry.',
          );
        }
        final grouped = <String, List<LedgerTransaction>>{};
        for (final transaction in transactions) {
          final key = AppDate.dayHeader(transaction.date);
          grouped.putIfAbsent(key, () => []).add(transaction);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final entry in grouped.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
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
                      Money.format(
                        entry.value.fold<int>(
                          0,
                          (sum, t) => sum + t.balanceEffectPaise,
                        ),
                        showSign: true,
                      ),
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(
                  children: [
                    for (var i = 0; i < entry.value.length; i++) ...[
                      TransactionTile(
                        transaction: entry.value[i],
                        showEntity: false,
                        showDate: false,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => TransactionDetailScreen(
                              transactionId: entry.value[i].id,
                            ),
                          ),
                        ),
                      ),
                      if (i < entry.value.length - 1)
                        Divider(
                          height: 1,
                          indent: 60,
                          color: AppColors.lineColor(context),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.onSurface;
    return Row(
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 10),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}
