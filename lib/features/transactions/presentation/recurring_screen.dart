import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/recurring_rule.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import 'recurring_form_screen.dart';

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recurring transactions'),
        actions: [
          IconButton(
            tooltip: 'Process due now',
            onPressed: () async {
              final n = await ref
                  .read(recurringRepositoryProvider)
                  .processDue();
              ref.read(dataRevisionProvider.notifier).bump();
              if (context.mounted) {
                showAppSnackBar(
                  context,
                  n == 0
                      ? 'No new transactions generated.'
                      : '$n transaction(s) generated.',
                );
              }
            },
            icon: const Icon(Icons.playlist_add_check_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const RecurringFormScreen())),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add recurring'),
      ),
      body: AsyncView<List<RecurringRule>>(
        value: rules,
        onRetry: () => ref.invalidate(recurringRulesProvider),
        data: (items) {
          if (items.isEmpty) {
            return const EmptyState(
              icon: Icons.repeat_rounded,
              title: 'No recurring transactions',
              message: 'Create a rule for rent, salary, EMI, or any repeating entry. Missed dates are detected and never duplicated.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _RuleCard(rule: items[index]),
          );
        },
      ),
    );
  }
}

class _RuleCard extends ConsumerWidget {
  const _RuleCard({required this.rule});
  final RecurringRule rule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = rule.type == TransactionType.send
        ? AppColors.negative(context)
        : AppColors.positive(context);
    return AppCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RecurringDetailScreen(ruleId: rule.id!),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(rule.type.icon, color: color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  rule.entityName,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                Money.format(rule.amountPaise),
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _chip(context, rule.frequencyLabel),
              _chip(context, rule.status.label),
              _chip(context, rule.autoCreate ? 'Auto-create' : 'Confirm first'),
              _chip(context, 'Next: ${AppDate.displayDate(rule.nextDueDate)}'),
            ],
          ),
          if ((rule.description ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              rule.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.muted(context)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.lineColor(context).withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(text, style: Theme.of(context).textTheme.labelSmall),
  );
}

class RecurringDetailScreen extends ConsumerWidget {
  const RecurringDetailScreen({super.key, required this.ruleId});
  final int ruleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringRulesProvider);
    final occs = ref.watch(recurringOccurrencesProvider(ruleId));
    return rules.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(child: Text('$e')),
      ),
      data: (items) {
        RecurringRule? rule;
        for (final r in items) {
          if (r.id == ruleId) {
            rule = r;
            break;
          }
        }
        if (rule == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Rule not found')),
          );
        }
        final theRule = rule;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Recurring rule'),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => RecurringFormScreen(existing: theRule),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  final ok = await showConfirmDialog(
                    context,
                    title: 'Delete recurring rule?',
                    message: 'This removes the rule and its occurrence history. Existing generated transactions are kept.',
                    confirmLabel: 'Delete',
                    destructive: true,
                  );
                  if (!ok || !context.mounted) return;
                  await ref.read(recurringRepositoryProvider).delete(ruleId);
                  ref.read(dataRevisionProvider.notifier).bump();
                  if (context.mounted) Navigator.pop(context);
                },
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      theRule.entityName,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${theRule.type.label} ${Money.format(theRule.amountPaise)} • ${theRule.frequencyLabel}',
                    ),
                    Text(
                      'Next due: ${AppDate.displayDate(theRule.nextDueDate)}',
                    ),
                    Text(
                      'Status: ${theRule.status.label} • ${theRule.autoCreate ? 'Auto-create' : 'Manual confirmation'}',
                    ),
                    Text(
                      'Payment mode: ${paymentModeLabelFromKey(theRule.paymentModeKey)}',
                    ),
                    Text(
                      theRule.type == TransactionType.send
                          ? 'Expect repayment: ${theRule.isRecoverable ? 'Yes' : 'No'}'
                          : 'Need to repay: ${theRule.isRepayable ? 'Yes' : 'No'}',
                    ),
                    if ((theRule.description ?? '').isNotEmpty)
                      Text('Notes: ${theRule.description}'),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonal(
                          onPressed: () async {
                            final next =
                                theRule.status == RecurrenceStatus.active
                                ? RecurrenceStatus.paused
                                : RecurrenceStatus.active;
                            await ref
                                .read(recurringRepositoryProvider)
                                .setStatus(ruleId, next);
                            ref.read(dataRevisionProvider.notifier).bump();
                          },
                          child: Text(
                            theRule.status == RecurrenceStatus.active
                                ? 'Pause'
                                : 'Resume',
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            final n = await ref
                                .read(recurringRepositoryProvider)
                                .processDue();
                            ref.read(dataRevisionProvider.notifier).bump();
                            if (context.mounted) {
                              showAppSnackBar(
                                context,
                                n == 0
                                    ? 'No new transactions generated.'
                                    : '$n transaction(s) generated.',
                              );
                            }
                          },
                          child: const Text('Process due now'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Occurrence history',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              occs.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Text('Could not load: $e'),
                data: (items) {
                  if (items.isEmpty) {
                    return const Text(
                      'No occurrences yet. Due dates will appear here when processed.',
                    );
                  }
                  return Column(
                    children: [
                      for (final occ in items)
                        Card(
                          child: ListTile(
                            title: Text(AppDate.displayDate(occ.scheduledDate)),
                            subtitle: Text(
                              occ.status.label +
                                  (occ.generatedTransactionId != null
                                      ? ' • TX #${occ.generatedTransactionId}'
                                      : ''),
                            ),
                            trailing:
                                occ.status == RecurrenceOccurrenceStatus.pending
                                ? Wrap(
                                    spacing: 0,
                                    children: [
                                      IconButton(
                                        tooltip: 'Generate',
                                        icon: const Icon(
                                          Icons.check_circle_outline_rounded,
                                        ),
                                        onPressed: () async {
                                          final ok = await showConfirmDialog(
                                            context,
                                            title: 'Generate transaction?',
                                            message:
                                                'This will create one transaction for ${AppDate.displayDate(occ.scheduledDate)}. It will not be duplicated.',
                                          );
                                          if (!ok) return;
                                          await ref
                                              .read(recurringRepositoryProvider)
                                              .generateOccurrence(
                                                occurrenceId: occ.id!,
                                                rule: theRule,
                                                scheduledDate:
                                                    occ.scheduledDate,
                                              );
                                          ref
                                              .read(
                                                dataRevisionProvider.notifier,
                                              )
                                              .bump();
                                        },
                                      ),
                                      IconButton(
                                        tooltip: 'Skip',
                                        icon: const Icon(
                                          Icons.do_not_disturb_alt_rounded,
                                        ),
                                        onPressed: () async {
                                          await ref
                                              .read(recurringRepositoryProvider)
                                              .skipOccurrence(occ.id!);
                                          ref
                                              .read(
                                                dataRevisionProvider.notifier,
                                              )
                                              .bump();
                                        },
                                      ),
                                    ],
                                  )
                                : null,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
