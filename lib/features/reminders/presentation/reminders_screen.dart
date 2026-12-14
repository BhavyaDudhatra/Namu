import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/payment_reminder.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../entities/presentation/entity_detail_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import 'reminder_form_screen.dart';

class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  int _filter = 0; // 0 pending, 1 completed, 2 all

  @override
  Widget build(BuildContext context) {
    final reminders = ref.watch(remindersProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminders'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_alert_rounded),
        label: const Text('New reminder'),
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<ReminderWithEntity>>(
          value: reminders,
          onRetry: () => ref.invalidate(remindersProvider),
          data: (all) {
            final pending = all
                .where((item) => item.reminder.status == ReminderStatus.pending)
                .toList();
            final completed = all
                .where((item) => item.reminder.status == ReminderStatus.completed)
                .toList();
            final visible = switch (_filter) {
              0 => pending,
              1 => completed,
              _ => all,
            };
            return RefreshIndicator(
              onRefresh: () async {
                ref.invalidate(remindersProvider);
                await ref.read(remindersProvider.future);
              },
              child: ListView(
                padding: pagePadding(context),
                children: [
                  _SummaryStrip(pending: pending),
                  const SizedBox(height: 14),
                  SegmentedButton<int>(
                    segments: [
                      ButtonSegment(
                        value: 0,
                        label: Text('Pending (${pending.length})'),
                        icon: const Icon(Icons.schedule_rounded, size: 17),
                      ),
                      ButtonSegment(
                        value: 1,
                        label: Text('Done (${completed.length})'),
                        icon: const Icon(Icons.check_circle_outline, size: 17),
                      ),
                      const ButtonSegment(
                        value: 2,
                        label: Text('All'),
                        icon: Icon(Icons.list_alt_rounded, size: 17),
                      ),
                    ],
                    selected: {_filter},
                    showSelectedIcon: false,
                    onSelectionChanged: (value) =>
                        setState(() => _filter = value.first),
                    style: ButtonStyle(
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                      ),
                      textStyle: const WidgetStatePropertyAll(
                        TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (visible.isEmpty)
                    EmptyState(
                      icon: _filter == 1
                          ? Icons.task_alt_rounded
                          : Icons.notifications_none_rounded,
                      title: _filter == 1
                          ? 'No completed reminders'
                          : 'No reminders yet',
                      message: _filter == 1
                          ? 'Marked reminders will appear here.'
                          : 'Add a due date and NAMU will notify you locally, '
                                'even when the app is closed.',
                      actionLabel:
                          _filter == 1 ? null : 'Create a reminder',
                      onAction: _filter == 1 ? null : () => _openForm(),
                    )
                  else
                    for (final item in visible)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _ReminderCard(
                          item: item,
                          onEdit: () => _openForm(item),
                          onToggle: () => _toggle(item),
                          onDelete: () => _delete(item),
                          onEntity: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => EntityDetailScreen(
                                entityId: item.reminder.entityId,
                              ),
                            ),
                          ),
                        ),
                      ),
                  const SizedBox(height: 8),
                  Text(
                    'Reminders are stored on this device and scheduled with '
                    'local notifications. They never affect ledger balances.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                      fontSize: 10.5,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openForm([ReminderWithEntity? existing]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReminderFormScreen(existing: existing),
      ),
    );
  }

  Future<void> _toggle(ReminderWithEntity item) async {
    final reminder = item.reminder;
    final id = reminder.id;
    if (id == null) return;
    final next = reminder.status == ReminderStatus.pending
        ? ReminderStatus.completed
        : ReminderStatus.pending;
    try {
      await ref.read(reminderRepositoryProvider).setStatus(id, next);
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(
        context,
        next == ReminderStatus.completed
            ? 'Reminder marked as completed.'
            : 'Reminder reopened.',
      );
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not update reminder: $error', error: true);
      }
    }
  }

  Future<void> _delete(ReminderWithEntity item) async {
    final id = item.reminder.id;
    if (id == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete reminder?',
      message:
          'The reminder for "${item.entityName}" will be removed and its '
          'local notification cancelled. Ledger balances are not affected.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed) return;
    try {
      await ref.read(reminderRepositoryProvider).delete(id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) showAppSnackBar(context, 'Reminder deleted.');
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not delete reminder: $error', error: true);
      }
    }
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({required this.pending});

  final List<ReminderWithEntity> pending;

  @override
  Widget build(BuildContext context) {
    final overdue = pending.where((item) => item.reminder.isOverdue).length;
    var total = 0;
    for (final item in pending) {
      total += item.reminder.amountPaise;
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: _Metric(
              label: 'Pending',
              value: '${pending.length}',
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          Container(
            width: 1,
            height: 30,
            color: AppColors.lineColor(context),
          ),
          Expanded(
            child: _Metric(
              label: 'Overdue',
              value: '$overdue',
              color: overdue > 0
                  ? AppColors.negative(context)
                  : AppColors.muted(context),
            ),
          ),
          Container(
            width: 1,
            height: 30,
            color: AppColors.lineColor(context),
          ),
          Expanded(
            flex: 2,
            child: _Metric(
              label: 'Amount pending',
              value: Money.format(total),
              color: AppColors.muted(context),
              alignEnd: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    required this.color,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final Color color;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment:
          alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.center,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.muted(context),
            fontSize: 10,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignEnd ? Alignment.centerRight : Alignment.center,
          child: Text(
            value,
            maxLines: 1,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.item,
    required this.onEdit,
    required this.onToggle,
    required this.onDelete,
    required this.onEntity,
  });

  final ReminderWithEntity item;
  final VoidCallback onEdit;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onEntity;

  @override
  Widget build(BuildContext context) {
    final reminder = item.reminder;
    final completed = reminder.status == ReminderStatus.completed;
    final overdue = reminder.isOverdue;
    final accent = completed
        ? AppColors.muted(context)
        : overdue
        ? AppColors.negative(context)
        : Theme.of(context).colorScheme.primary;
    return AppCard(
      onTap: onEntity,
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      borderColor: overdue && !completed
          ? AppColors.negative(context).withValues(alpha: 0.35)
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              completed
                  ? Icons.task_alt_rounded
                  : overdue
                  ? Icons.notification_important_rounded
                  : Icons.notifications_active_outlined,
              color: accent,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.entityName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          decoration:
                              completed ? TextDecoration.lineThrough : null,
                          color: completed ? AppColors.muted(context) : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      Money.format(reminder.amountPaise),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: completed ? AppColors.muted(context) : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(
                      Icons.event_outlined,
                      size: 13,
                      color: AppColors.muted(context),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        '${AppDate.displayDate(reminder.dueDate)} · '
                        '${_dueLabel(reminder)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: overdue && !completed
                              ? AppColors.negative(context)
                              : AppColors.muted(context),
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                    if (!completed) ...[
                      const SizedBox(width: 6),
                      TypePill(type: item.entityType, compact: true),
                    ],
                  ],
                ),
                if (reminder.notes?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 5),
                  Text(
                    reminder.notes!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Reminder actions',
            onSelected: (value) {
              switch (value) {
                case 'toggle':
                  onToggle();
                  break;
                case 'edit':
                  onEdit();
                  break;
                case 'delete':
                  onDelete();
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'toggle',
                child: Row(
                  children: [
                    Icon(
                      completed
                          ? Icons.replay_rounded
                          : Icons.check_circle_outline_rounded,
                      size: 19,
                    ),
                    const SizedBox(width: 10),
                    Text(completed ? 'Reopen' : 'Mark completed'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit_outlined, size: 19),
                    SizedBox(width: 10),
                    Text('Edit'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Delete',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _dueLabel(PaymentReminder reminder) {
    final days = reminder.daysUntilDue;
    if (days == 0) return 'Due today';
    if (days == 1) return 'Due tomorrow';
    if (days == -1) return '1 day overdue';
    if (days < 0) return '${-days} days overdue';
    return 'in $days days';
  }
}
