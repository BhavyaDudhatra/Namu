import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/attachment_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/payable_allocation.dart';
import '../../../shared/models/receivable_allocation.dart';
import '../../../shared/models/settlement_summary.dart';
import '../../../shared/models/transaction_template.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../entities/presentation/entity_detail_screen.dart';
import 'attachment_viewer_screen.dart';
import 'template_form_screen.dart';
import 'transaction_form_screen.dart';

class TransactionDetailScreen extends ConsumerStatefulWidget {
  const TransactionDetailScreen({super.key, required this.transactionId});

  final int transactionId;

  @override
  ConsumerState<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState
    extends ConsumerState<TransactionDetailScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(transactionProvider(widget.transactionId));

    return AsyncView<LedgerTransaction?>(
      value: value,
      onRetry: () => ref.invalidate(transactionProvider(widget.transactionId)),
      data: (transaction) {
        if (transaction == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Transaction')),
            body: const EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Transaction not found',
              message: 'This entry may have been deleted.',
            ),
          );
        }
        return _buildScaffold(transaction);
      },
    );
  }

  Widget _buildScaffold(LedgerTransaction transaction) {
    return Scaffold(
      appBar: AppBar(
        title: Text(transaction.reference),
        actions: [
          PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: 'Transaction actions',
            onSelected: (value) {
              if (value == 'edit') {
                _edit(transaction);
              } else if (value == 'repeat') {
                _quickRepeat(transaction);
              } else if (value == 'template') {
                _saveAsTemplate(transaction);
              } else if (value == 'delete') {
                _delete(transaction);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'edit',
                child: _MenuRow(icon: Icons.edit_outlined, label: 'Edit'),
              ),
              PopupMenuItem(
                value: 'repeat',
                child: _MenuRow(
                  icon: Icons.replay_rounded,
                  label: 'Quick repeat',
                ),
              ),
              PopupMenuItem(
                value: 'template',
                child: _MenuRow(
                  icon: Icons.bookmark_add_outlined,
                  label: 'Save as template',
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: _MenuRow(
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete',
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
        child: ListView(
          padding: pagePadding(context),
          children: [
            _AmountHero(transaction: transaction),
            const SizedBox(height: 14),
            _EntityCard(
              transaction: transaction,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      EntityDetailScreen(entityId: transaction.entityId),
                ),
              ),
            ),
            const SectionTitle(title: 'Transaction details'),
            AppCard(
              child: Column(
                children: [
                  DetailRow(
                    label: 'Direction',
                    icon: transaction.isSend
                        ? Icons.north_east_rounded
                        : Icons.south_west_rounded,
                    value: transaction.type.sentenceLabel,
                    valueColor: transaction.isSend
                        ? AppColors.negative(context)
                        : AppColors.positive(context),
                  ),
                  if (transaction.isSend)
                    DetailRow(
                      label: 'Obligation',
                      icon: transaction.isRecoverable
                          ? Icons.reply_rounded
                          : Icons.volunteer_activism_outlined,
                      value: transaction.isRecoverable
                          ? 'Recoverable — I expect to get this money back.'
                          : 'Non-recoverable — I do not expect to get this money back.',
                      valueColor: transaction.isRecoverable
                          ? AppColors.positive(context)
                          : AppColors.muted(context),
                    )
                  else
                    DetailRow(
                      label: 'Obligation',
                      icon: transaction.isRepayable
                          ? Icons.account_balance_outlined
                          : Icons.volunteer_activism_outlined,
                      value: transaction.isRepayable
                          ? 'Repayable — I need to return this money.'
                          : 'Non-repayable — I do not need to return this money.',
                      valueColor: transaction.isRepayable
                          ? AppColors.negative(context)
                          : AppColors.muted(context),
                    ),
                  DetailRow(
                    label: 'Amount',
                    icon: Icons.currency_rupee_rounded,
                    value: Money.format(transaction.amountPaise),
                  ),
                  DetailRow(
                    label: 'Date',
                    icon: Icons.calendar_month_outlined,
                    value: transaction.dateLabel,
                  ),
                  DetailRow(
                    label: 'Time',
                    icon: Icons.schedule_rounded,
                    value: transaction.timeLabel,
                  ),
                  DetailRow(
                    label: 'Payment mode',
                    icon: transaction.paymentModeIcon,
                    value: transaction.paymentModeLabel,
                  ),
                  DetailRow(
                    label: 'Category',
                    icon: Icons.category_outlined,
                    value: transaction.categoryLabel,
                    valueColor: transaction.categoryColorValue == null
                        ? null
                        : Color(transaction.categoryColorValue!),
                  ),
                  DetailRow(
                    label: 'Tags',
                    icon: Icons.sell_outlined,
                    value: transaction.tagsLabel,
                  ),
                  DetailRow(
                    label: 'Location',
                    icon: Icons.location_on_outlined,
                    value: transaction.location?.trim().isNotEmpty == true
                        ? transaction.location!
                        : 'Not provided',
                  ),
                  DetailRow(
                    label: 'Notes',
                    icon: Icons.notes_rounded,
                    value: transaction.description?.trim().isNotEmpty == true
                        ? transaction.description!
                        : 'No notes',
                  ),
                  if (transaction.dueDate != null)
                    DetailRow(
                      label: 'Due date',
                      icon: Icons.event_outlined,
                      value: AppDate.displayDate(transaction.dueDate!),
                    ),
                  if (transaction.expectedReturnDate != null)
                    DetailRow(
                      label: transaction.isPayablePrincipal
                          ? 'Expected repayment'
                          : 'Expected return',
                      icon: Icons.event_available_outlined,
                      value: AppDate.displayDate(
                        transaction.expectedReturnDate!,
                      ),
                    ),
                  DetailRow(
                    label: 'Recorded',
                    icon: Icons.history_rounded,
                    value: AppDate.displayDateTime(
                      transaction.createdAt,
                      AppDate.isoTime(transaction.createdAt),
                    ),
                  ),
                  if (transaction.hasCreator)
                    DetailRow(
                      label: 'Created by',
                      icon: Icons.person_outline_rounded,
                      value: transaction.createdBy!.trim(),
                    ),
                  if (transaction.syncId != null &&
                      transaction.syncId!.trim().isNotEmpty)
                    DetailRow(
                      label: 'Transaction ID',
                      icon: Icons.fingerprint_outlined,
                      value: transaction.syncShortId,
                      trailing: IconButton(
                        tooltip: 'Copy Transaction ID',
                        visualDensity: VisualDensity.compact,
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 32,
                          minHeight: 32,
                        ),
                        icon: const Icon(Icons.copy_outlined),
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: transaction.syncId!),
                          );
                          if (!mounted) return;
                          showAppSnackBar(
                            context,
                            'Transaction ID copied — same on every phone '
                            'sharing this book',
                          );
                        },
                      ),
                    ),
                  if (transaction.updatedAt
                          .difference(transaction.createdAt)
                          .inSeconds
                          .abs() >
                      1)
                    DetailRow(
                      label: 'Updated',
                      icon: Icons.update_rounded,
                      value: AppDate.displayDateTime(
                        transaction.updatedAt,
                        AppDate.isoTime(transaction.updatedAt),
                      ),
                    ),
                ],
              ),
            ),
            if (transaction.isReceivablePrincipal) ...[
              const SectionTitle(
                title: 'Repayment settlement',
                subtitle:
                    'Partial repayments linked to this recoverable payment',
              ),
              AsyncView<SettlementSummary>(
                value: ref.watch(settlementSummaryProvider(transaction.id)),
                onRetry: () =>
                    ref.invalidate(settlementSummaryProvider(transaction.id)),
                data: (summary) => _SettlementCard(
                  summary: summary,
                  onDeleteAllocation: (id) => _deleteAllocation(id),
                ),
              ),
            ],
            if (transaction.isPayablePrincipal) ...[
              const SectionTitle(
                title: 'Borrowed money settlement',
                subtitle:
                    'Repayments sent that have been linked to this borrowing',
              ),
              AsyncView<PayableSettlementSummary>(
                value: ref.watch(payableSummaryProvider(transaction.id)),
                onRetry: () =>
                    ref.invalidate(payableSummaryProvider(transaction.id)),
                data: (summary) => _PayableSettlementCard(
                  summary: summary,
                  onDeleteAllocation: (id) => _deletePayableAllocation(id),
                ),
              ),
            ],
            if (!transaction.isSend && !transaction.isRepayable) ...[
              const SectionTitle(
                title: 'Repayment allocation',
                subtitle:
                    'Link this money received to an outstanding loan/advance',
              ),
              AsyncView<
                ({
                  int receivedPaise,
                  int allocatedPaise,
                  int unallocatedPaise,
                  List<ReceivableAllocation> allocations,
                })
              >(
                value: ref.watch(receiveSettlementProvider(transaction.id)),
                onRetry: () =>
                    ref.invalidate(receiveSettlementProvider(transaction.id)),
                data: (summary) => _ReceiveSettlementCard(
                  transaction: transaction,
                  summary: summary,
                  onFifo: () => _allocateFifo(transaction),
                  onManual: () => _openManualAllocation(transaction, summary),
                  onDeleteAllocation: (id) => _deleteAllocation(id),
                ),
              ),
            ],
            if (transaction.isSend && !transaction.isRecoverable) ...[
              const SectionTitle(
                title: 'Repayment allocation',
                subtitle: 'Link this money sent to borrowed money that needs repayment',
              ),
              AsyncView<
                ({
                  int sentPaise,
                  int allocatedPaise,
                  int unallocatedPaise,
                  List<PayableAllocation> allocations,
                })
              >(
                value: ref.watch(
                  repaymentSendSettlementProvider(transaction.id),
                ),
                onRetry: () => ref.invalidate(
                  repaymentSendSettlementProvider(transaction.id),
                ),
                data: (summary) => _RepaymentSendCard(
                  transaction: transaction,
                  summary: summary,
                  onFifo: () => _allocatePayableFifo(transaction),
                  onManual: () =>
                      _openManualPayableAllocation(transaction, summary),
                  onDeleteAllocation: (id) => _deletePayableAllocation(id),
                ),
              ),
            ],
            if (transaction.attachments.isNotEmpty) ...[
              const SectionTitle(
                title: 'Attachments',
                subtitle: 'Stored privately on this device',
              ),
              _AttachmentsSection(attachments: transaction.attachments),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _edit(transaction),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : () => _delete(transaction),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('Delete'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => _quickRepeat(transaction),
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text('Quick repeat'),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Deleting an entry recalculates the entity balance immediately. '
              'The audit log keeps a record of the change.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.muted(context), fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteAllocation(int allocationId) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove repayment link?',
      message: 'This removes the allocation. The original transactions stay unchanged.',
      confirmLabel: 'Remove',
      destructive: true,
      icon: Icons.link_off_rounded,
    );
    if (!confirmed) return;
    try {
      await ref
          .read(settlementRepositoryProvider)
          .deleteAllocation(allocationId);
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(settlementSummaryProvider(widget.transactionId));
      ref.invalidate(receiveSettlementProvider(widget.transactionId));
      if (mounted) showAppSnackBar(context, 'Repayment link removed.');
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not remove link: ${error.toString()}',
          error: true,
        );
      }
    }
  }

  Future<void> _deletePayableAllocation(int allocationId) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Remove repayment link?',
      message: 'This removes the repayment link. The borrowing and the sent transaction stay unchanged.',
      confirmLabel: 'Remove',
      destructive: true,
      icon: Icons.link_off_rounded,
    );
    if (!confirmed) return;
    try {
      await ref
          .read(settlementRepositoryProvider)
          .deletePayableAllocation(allocationId);
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(payableSummaryProvider(widget.transactionId));
      ref.invalidate(repaymentSendSettlementProvider(widget.transactionId));
      if (mounted) showAppSnackBar(context, 'Repayment link removed.');
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not remove link: ${error.toString()}',
          error: true,
        );
      }
    }
  }

  Future<void> _allocatePayableFifo(LedgerTransaction send) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Allocate using FIFO?',
      message:
          'The sent amount will be linked to the oldest borrowed-money '
          'payables for ${send.entityName}, up to the available amount.',
      confirmLabel: 'Allocate',
      icon: Icons.account_tree_outlined,
    );
    if (!confirmed) return;
    try {
      final ids = await ref
          .read(settlementRepositoryProvider)
          .allocatePayableFifo(repaymentTransactionId: send.id);
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(repaymentSendSettlementProvider(send.id));
      if (mounted) {
        showAppSnackBar(
          context,
          ids.isEmpty
              ? 'No outstanding borrowed money to repay.'
              : 'FIFO allocation saved (${ids.length} link${ids.length == 1 ? '' : 's'}).',
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not allocate: ${error.toString()}',
          error: true,
        );
      }
    }
  }

  Future<void> _openManualPayableAllocation(
    LedgerTransaction send,
    ({
      int sentPaise,
      int allocatedPaise,
      int unallocatedPaise,
      List<PayableAllocation> allocations,
    })
    summary,
  ) async {
    final targets = await ref.read(
      outstandingRepayableReceivesProvider(send.entityId).future,
    );
    if (!mounted) return;
    if (targets.isEmpty) {
      if (mounted) {
        showAppSnackBar(
          context,
          'No outstanding borrowed money for this entity.',
          error: true,
        );
      }
      return;
    }
    int selectedId = (targets.first['id'] as num).toInt();
    int selectedRemaining =
        (targets.first['remaining_paise'] as num?)?.toInt() ?? 0;
    int maxForSelected() => summary.unallocatedPaise < selectedRemaining
        ? summary.unallocatedPaise
        : selectedRemaining;
    final amountController = TextEditingController(
      text: Money.toInput(maxForSelected()),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: const Text('Link repayment manually'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sent: ${Money.format(summary.sentPaise)}'),
              Text(
                'Available to allocate: ${Money.format(summary.unallocatedPaise)}',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: selectedId,
                items: targets.map((row) {
                  final id = (row['id'] as num).toInt();
                  final remaining =
                      (row['remaining_paise'] as num?)?.toInt() ?? 0;
                  final desc =
                      row['description'] as String? ?? 'Borrowed money';
                  return DropdownMenuItem<int>(
                    value: id,
                    child: Text(
                      'TX #$id — ${Money.format(remaining)} to repay — $desc',
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value == null) return;
                  setStateDialog(() {
                    selectedId = value;
                    final row = targets.firstWhere(
                      (r) => (r['id'] as num).toInt() == value,
                    );
                    selectedRemaining =
                        (row['remaining_paise'] as num?)?.toInt() ?? 0;
                    amountController.text = Money.toInput(maxForSelected());
                  });
                },
                decoration: const InputDecoration(
                  labelText: 'Outstanding borrowing',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount to link',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Link'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final amount = Money.parseToPaise(amountController.text);
    if (amount == null || amount <= 0) {
      if (mounted) {
        showAppSnackBar(context, 'Enter a valid amount.', error: true);
      }
      return;
    }
    try {
      await ref
          .read(settlementRepositoryProvider)
          .allocatePayable(
            payableTransactionId: selectedId,
            repaymentTransactionId: send.id,
            amountPaise: amount,
          );
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(repaymentSendSettlementProvider(send.id));
      ref.invalidate(payableSummaryProvider(selectedId));
      if (mounted) showAppSnackBar(context, 'Repayment linked.');
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not link: ${error.toString()}',
          error: true,
        );
      }
    }
  }

  Future<void> _allocateFifo(LedgerTransaction receive) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Allocate using FIFO?',
      message:
          'The received amount will be linked to the oldest outstanding '
          'recoverable payments for ${receive.entityName}, up to the available amount.',
      confirmLabel: 'Allocate',
      icon: Icons.account_tree_outlined,
    );
    if (!confirmed) return;
    try {
      final ids = await ref
          .read(settlementRepositoryProvider)
          .allocateFifo(receiveTransactionId: receive.id);
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(receiveSettlementProvider(receive.id));
      if (mounted) {
        showAppSnackBar(
          context,
          ids.isEmpty
              ? 'No outstanding recoverable payments to allocate.'
              : 'FIFO allocation saved (${ids.length} link${ids.length == 1 ? '' : 's'}).',
        );
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not allocate: ${error.toString()}',
          error: true,
        );
      }
    }
  }

  Future<void> _openManualAllocation(
    LedgerTransaction receive,
    ({
      int receivedPaise,
      int allocatedPaise,
      int unallocatedPaise,
      List<ReceivableAllocation> allocations,
    })
    summary,
  ) async {
    final targets = await ref.read(
      outstandingRecoverableSendsProvider(receive.entityId).future,
    );
    if (!mounted) return;
    if (targets.isEmpty) {
      if (mounted) {
        showAppSnackBar(
          context,
          'No outstanding recoverable payments for this entity.',
          error: true,
        );
      }
      return;
    }
    int selectedId = (targets.first['id'] as num).toInt();
    int selectedRemaining =
        (targets.first['remaining_paise'] as num?)?.toInt() ?? 0;
    int maxForSelected() => summary.unallocatedPaise < selectedRemaining
        ? summary.unallocatedPaise
        : selectedRemaining;
    final amountController = TextEditingController(
      text: Money.toInput(maxForSelected()),
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: const Text('Link repayment manually'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Receive: ${Money.format(summary.receivedPaise)}'),
              Text(
                'Available to allocate: ${Money.format(summary.unallocatedPaise)}',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: selectedId,
                items: targets.map((row) {
                  final id = (row['id'] as num).toInt();
                  final remaining =
                      (row['remaining_paise'] as num?)?.toInt() ?? 0;
                  final desc =
                      row['description'] as String? ?? 'Recoverable payment';
                  return DropdownMenuItem<int>(
                    value: id,
                    child: Text(
                      'TX #$id — ${Money.format(remaining)} due — $desc',
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value == null) return;
                  setStateDialog(() {
                    selectedId = value;
                    final row = targets.firstWhere(
                      (r) => (r['id'] as num).toInt() == value,
                    );
                    selectedRemaining =
                        (row['remaining_paise'] as num?)?.toInt() ?? 0;
                    amountController.text = Money.toInput(maxForSelected());
                  });
                },
                decoration: const InputDecoration(
                  labelText: 'Outstanding payment',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount to link',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Link'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final amount = Money.parseToPaise(amountController.text);
    if (amount == null || amount <= 0) {
      if (mounted) {
        showAppSnackBar(context, 'Enter a valid amount.', error: true);
      }
      return;
    }
    try {
      await ref
          .read(settlementRepositoryProvider)
          .allocate(
            recoverableTransactionId: selectedId,
            receiveTransactionId: receive.id,
            amountPaise: amount,
          );
      ref.read(dataRevisionProvider.notifier).bump();
      ref.invalidate(receiveSettlementProvider(receive.id));
      if (mounted) showAppSnackBar(context, 'Repayment linked.');
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not link: ${error.toString()}',
          error: true,
        );
      }
    }
  }

  Future<void> _edit(LedgerTransaction transaction) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(transactionId: transaction.id),
      ),
    );
    if (mounted) ref.invalidate(transactionProvider(widget.transactionId));
  }

  Future<void> _quickRepeat(LedgerTransaction transaction) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          draft: TransactionDraft.fromTransaction(transaction),
        ),
      ),
    );
    if (saved == true && mounted) {
      showAppSnackBar(context, 'New transaction saved independently.');
    }
  }

  Future<void> _saveAsTemplate(LedgerTransaction transaction) async {
    final draft = TransactionDraft.fromTransaction(transaction);
    final label = (transaction.description ?? '').trim().isNotEmpty
        ? transaction.description!.trim()
        : transaction.type.sentenceLabel;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TemplateFormScreen(
          initialDraft: draft,
          initialName: '$label — ${transaction.entityName}',
        ),
      ),
    );
  }

  Future<void> _delete(LedgerTransaction transaction) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete transaction?',
      message:
          'This moves the ${transaction.type.label.toLowerCase()} '
          'entry of ${Money.format(transaction.amountPaise)} for '
          '"${transaction.entityName}" to trash. The entity balance will be '
          'recalculated. Restore it anytime from Settings > Trash.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed) return;
    setState(() => _busy = true);
    try {
      final attachments = await ref
          .read(transactionRepositoryProvider)
          .delete(transaction.id);
      for (final attachment in attachments) {
        await AttachmentService.instance.deleteFile(attachment.filePath);
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(context, 'Transaction deleted. Balance updated.');
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not delete: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _SettlementCard extends StatelessWidget {
  const _SettlementCard({
    required this.summary,
    required this.onDeleteAllocation,
  });

  final SettlementSummary summary;
  final ValueChanged<int> onDeleteAllocation;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.trending_down_rounded, size: 18),
              const SizedBox(width: 8),
              Text(
                'Settlement progress',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: summary.progress,
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 10),
          DetailRow(
            label: 'Original amount',
            icon: Icons.currency_rupee_rounded,
            value: Money.format(summary.originalPaise),
          ),
          DetailRow(
            label: 'Total returned',
            icon: Icons.south_west_rounded,
            value: Money.format(summary.allocatedPaise),
            valueColor: AppColors.positive(context),
          ),
          DetailRow(
            label: 'Remaining due',
            icon: Icons.schedule_rounded,
            value: Money.format(summary.remainingPaise),
            valueColor: summary.isSettled
                ? AppColors.positive(context)
                : AppColors.negative(context),
          ),
          if (summary.allocations.isNotEmpty) ...[
            const Divider(height: 22),
            Text(
              'Repayment history',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final allocation in summary.allocations)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 18,
                  child: Icon(Icons.south_west_rounded, size: 16),
                ),
                title: Text(
                  Money.format(allocation.allocatedAmountPaise),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Receive TX #${allocation.receiveTransactionId} • ${AppDate.displayDate(allocation.createdAt)}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove link',
                  onPressed: () => onDeleteAllocation(allocation.id!),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

typedef ReceiveSettlementSummary = ({
  int receivedPaise,
  int allocatedPaise,
  int unallocatedPaise,
  List<ReceivableAllocation> allocations,
});

class _ReceiveSettlementCard extends StatelessWidget {
  const _ReceiveSettlementCard({
    required this.transaction,
    required this.summary,
    required this.onFifo,
    required this.onManual,
    required this.onDeleteAllocation,
  });

  final LedgerTransaction transaction;
  final ReceiveSettlementSummary summary;
  final VoidCallback onFifo;
  final VoidCallback onManual;
  final ValueChanged<int> onDeleteAllocation;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DetailRow(
            label: 'Amount received',
            icon: Icons.south_west_rounded,
            value: Money.format(summary.receivedPaise),
          ),
          DetailRow(
            label: 'Allocated as repayment',
            icon: Icons.link_rounded,
            value: Money.format(summary.allocatedPaise),
          ),
          DetailRow(
            label: 'Unallocated (general receipt)',
            icon: Icons.account_balance_wallet_outlined,
            value: Money.format(summary.unallocatedPaise),
          ),
          if (summary.unallocatedPaise > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onFifo,
                    icon: const Icon(Icons.account_tree_outlined, size: 17),
                    label: const Text('FIFO'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onManual,
                    icon: Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Manual'),
                  ),
                ),
              ],
            ),
          ],
          if (summary.allocations.isNotEmpty) ...[
            const Divider(height: 22),
            Text(
              'Linked to',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final allocation in summary.allocations)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 18,
                  child: Icon(Icons.reply_rounded, size: 16),
                ),
                title: Text(
                  Money.format(allocation.allocatedAmountPaise),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Recoverable Send TX #${allocation.recoverableTransactionId}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove link',
                  onPressed: () => onDeleteAllocation(allocation.id!),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PayableSettlementCard extends StatelessWidget {
  const _PayableSettlementCard({
    required this.summary,
    required this.onDeleteAllocation,
  });

  final PayableSettlementSummary summary;
  final ValueChanged<int> onDeleteAllocation;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.trending_down_rounded, size: 18),
              const SizedBox(width: 8),
              Text(
                'Repayment progress',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: summary.progress,
            minHeight: 8,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 10),
          DetailRow(
            label: 'Original borrowed',
            icon: Icons.currency_rupee_rounded,
            value: Money.format(summary.originalPaise),
          ),
          DetailRow(
            label: 'Total repaid',
            icon: Icons.north_east_rounded,
            value: Money.format(summary.allocatedPaise),
            valueColor: AppColors.positive(context),
          ),
          DetailRow(
            label: 'Remaining payable',
            icon: Icons.schedule_rounded,
            value: Money.format(summary.remainingPaise),
            valueColor: summary.isSettled
                ? AppColors.positive(context)
                : AppColors.negative(context),
          ),
          if (summary.allocations.isNotEmpty) ...[
            const Divider(height: 22),
            Text(
              'Repayment history',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final allocation in summary.allocations)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 18,
                  child: Icon(Icons.north_east_rounded, size: 16),
                ),
                title: Text(
                  Money.format(allocation.allocatedAmountPaise),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Send TX #${allocation.repaymentTransactionId} • ${AppDate.displayDate(allocation.createdAt)}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove link',
                  onPressed: () => onDeleteAllocation(allocation.id!),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

typedef RepaymentSendSettlementSummary = ({
  int sentPaise,
  int allocatedPaise,
  int unallocatedPaise,
  List<PayableAllocation> allocations,
});

class _RepaymentSendCard extends StatelessWidget {
  const _RepaymentSendCard({
    required this.transaction,
    required this.summary,
    required this.onFifo,
    required this.onManual,
    required this.onDeleteAllocation,
  });

  final LedgerTransaction transaction;
  final RepaymentSendSettlementSummary summary;
  final VoidCallback onFifo;
  final VoidCallback onManual;
  final ValueChanged<int> onDeleteAllocation;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DetailRow(
            label: 'Amount sent',
            icon: Icons.north_east_rounded,
            value: Money.format(summary.sentPaise),
          ),
          DetailRow(
            label: 'Allocated as repayment',
            icon: Icons.link_rounded,
            value: Money.format(summary.allocatedPaise),
          ),
          DetailRow(
            label: 'Unallocated (general expense)',
            icon: Icons.account_balance_wallet_outlined,
            value: Money.format(summary.unallocatedPaise),
          ),
          if (summary.unallocatedPaise > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onFifo,
                    icon: const Icon(Icons.account_tree_outlined, size: 17),
                    label: const Text('FIFO'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onManual,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Manual'),
                  ),
                ),
              ],
            ),
          ],
          if (summary.allocations.isNotEmpty) ...[
            const Divider(height: 22),
            Text(
              'Linked to',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            for (final allocation in summary.allocations)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  radius: 18,
                  child: Icon(Icons.reply_rounded, size: 16),
                ),
                title: Text(
                  Money.format(allocation.allocatedAmountPaise),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  'Repayable Receive TX #${allocation.payableTransactionId}',
                ),
                trailing: IconButton(
                  tooltip: 'Remove link',
                  onPressed: () => onDeleteAllocation(allocation.id!),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _AmountHero extends StatelessWidget {
  const _AmountHero({required this.transaction});

  final LedgerTransaction transaction;

  @override
  Widget build(BuildContext context) {
    final sent = transaction.isSend;
    final color = sent
        ? AppColors.negative(context)
        : AppColors.positive(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: sent
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFB84F38), Color(0xFF9A3A29)],
              )
            : AppColors.heroGradient,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.25),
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
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Icon(
                      sent
                          ? Icons.north_east_rounded
                          : Icons.south_west_rounded,
                      size: 13,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      transaction.type.sentenceLabel.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              ModePill(
                compact: true,
                modeKey: transaction.paymentModeStorageKey,
              ),
            ],
          ),
          const SizedBox(height: 14),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.format(transaction.amountPaise, showSign: true),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 36,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${transaction.dateLabel} · ${transaction.timeLabel}',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 11.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _EntityCard extends StatelessWidget {
  const _EntityCard({required this.transaction, required this.onTap});

  final LedgerTransaction transaction;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          EntityAvatar(
            name: transaction.entityName,
            type: transaction.entityType,
            size: 42,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.entityName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${transaction.entityType.label} · View full ledger',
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

class _AttachmentsSection extends StatelessWidget {
  const _AttachmentsSection({required this.attachments});

  final List<TransactionAttachment> attachments;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, attachment) in attachments.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  if (attachment.isImage)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: _AttachmentThumb(attachment: attachment),
                      ),
                    )
                  else
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.muted(context).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.description_outlined, size: 20),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          attachment.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          '${_sizeLabel(attachment)} • '
                          '${AppDate.displayDate(attachment.createdAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppColors.muted(context),
                                fontSize: 10.5,
                              ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => _open(context, index),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _open(BuildContext context, int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AttachmentViewerScreen(
          attachments: attachments,
          initialIndex: index,
        ),
      ),
    );
  }

  String _sizeLabel(TransactionAttachment attachment) {
    try {
      final file = File(attachment.filePath);
      if (!file.existsSync()) return 'Unavailable';
      final bytes = file.lengthSync();
      if (bytes < 1024) return '$bytes B';
      if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    } catch (_) {
      return 'Unknown size';
    }
  }
}

class _AttachmentThumb extends StatelessWidget {
  const _AttachmentThumb({required this.attachment});

  final TransactionAttachment attachment;

  @override
  Widget build(BuildContext context) {
    final file = File(attachment.filePath);
    if (!file.existsSync()) {
      return Container(
        color: AppColors.muted(context).withValues(alpha: 0.10),
        child: Icon(
          Icons.broken_image_outlined,
          color: AppColors.muted(context),
        ),
      );
    }
    return Image.file(file, fit: BoxFit.cover);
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
