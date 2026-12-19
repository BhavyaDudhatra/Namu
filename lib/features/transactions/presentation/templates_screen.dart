import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/transaction_template.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import 'template_form_screen.dart';
import 'transaction_form_screen.dart';

class TemplatesScreen extends ConsumerStatefulWidget {
  const TemplatesScreen({super.key});

  @override
  ConsumerState<TemplatesScreen> createState() => _TemplatesScreenState();
}

class _TemplatesScreenState extends ConsumerState<TemplatesScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final templates = ref.watch(templatesProvider(_query));
    return Scaffold(
      appBar: AppBar(title: const Text('Transaction templates')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const TemplateFormScreen())),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add template'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search templates',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
          Expanded(
            child: AsyncView<List<TransactionTemplate>>(
              value: templates,
              onRetry: () => ref.invalidate(templatesProvider(_query)),
              data: (items) {
                if (items.isEmpty) {
                  return EmptyState(
                    icon: Icons.description_outlined,
                    title: _query.trim().isEmpty
                        ? 'No templates yet'
                        : 'No matching templates',
                    message: _query.trim().isEmpty
                        ? 'Save common transactions as templates so you can record them quickly without retyping.'
                        : 'Try a different name, entity, category, tag, or note.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) =>
                      _TemplateCard(template: items[index]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TemplateCard extends ConsumerWidget {
  const _TemplateCard({required this.template});
  final TransactionTemplate template;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = template.type == TransactionType.send
        ? AppColors.negative(context)
        : AppColors.positive(context);
    return AppCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TemplateDetailScreen(templateId: template.id!),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(template.type.icon, color: color, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  template.name,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                Money.format(template.amountPaise),
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${template.entityName} • ${template.paymentModeLabel}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.muted(context)),
          ),
          if ((template.description ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              template.description!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.tonalIcon(
                onPressed: () => _useTemplate(context),
                icon: const Icon(Icons.playlist_add_rounded, size: 18),
                label: const Text('Use'),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Duplicate',
                onPressed: () async {
                  await ref
                      .read(templateRepositoryProvider)
                      .duplicate(template.id!);
                  ref.read(dataRevisionProvider.notifier).bump();
                },
                icon: const Icon(Icons.copy_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _useTemplate(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TransactionFormScreen(
          draft: TransactionDraft.fromTemplate(template),
        ),
      ),
    );
  }
}

class TemplateDetailScreen extends ConsumerWidget {
  const TemplateDetailScreen({super.key, required this.templateId});
  final int templateId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(templateProvider(templateId));
    return AsyncView<TransactionTemplate?>(
      value: value,
      onRetry: () => ref.invalidate(templateProvider(templateId)),
      data: (template) {
        if (template == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Template')),
            body: const EmptyState(
              icon: Icons.description_outlined,
              title: 'Template not found',
              message: 'This template may have been deleted.',
            ),
          );
        }
        return _buildScaffold(context, ref, template);
      },
    );
  }

  Widget _buildScaffold(
    BuildContext context,
    WidgetRef ref,
    TransactionTemplate template,
  ) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Template'),
        actions: [
          IconButton(
            tooltip: 'Edit',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TemplateFormScreen(existing: template),
              ),
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              if (value == 'rename') {
                await _rename(context, ref, template);
              } else if (value == 'duplicate') {
                await ref
                    .read(templateRepositoryProvider)
                    .duplicate(template.id!);
                ref.read(dataRevisionProvider.notifier).bump();
                if (context.mounted) {
                  showAppSnackBar(context, 'Template duplicated.');
                }
              } else if (value == 'delete') {
                await _delete(context, ref, template);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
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
                  template.name,
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  '${template.type.label} • ${Money.format(template.amountPaise)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Using this template creates a new transaction. Nothing is saved until you confirm the transaction.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.muted(context)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                DetailRow(label: 'Entity', value: template.entityName),
                DetailRow(label: 'Type', value: template.type.label),
                DetailRow(
                  label: 'Amount',
                  value: Money.format(template.amountPaise),
                ),
                DetailRow(
                  label: 'Payment mode',
                  value: template.paymentModeLabel,
                ),
                DetailRow(
                  label: 'Default time',
                  value: template.transactionTime,
                ),
                DetailRow(label: 'Category', value: template.categoryLabel),
                DetailRow(label: 'Tags', value: template.tagsLabel),
                if (template.type == TransactionType.send)
                  DetailRow(
                    label: 'Expect repayment?',
                    value: template.isRecoverable ? 'Yes' : 'No',
                  )
                else
                  DetailRow(
                    label: 'Need to repay?',
                    value: template.isRepayable ? 'Yes' : 'No',
                  ),
                DetailRow(
                  label: 'Due date',
                  value: template.dueDate == null
                      ? 'None'
                      : AppDate.displayDate(template.dueDate!),
                ),
                DetailRow(
                  label: 'Expected return',
                  value: template.expectedReturnDate == null
                      ? 'None'
                      : AppDate.displayDate(template.expectedReturnDate!),
                ),
                DetailRow(
                  label: 'Notes',
                  value: (template.description ?? '').trim().isEmpty
                      ? 'None'
                      : template.description!.trim(),
                ),
                DetailRow(
                  label: 'Location',
                  value: (template.location ?? '').trim().isEmpty
                      ? 'None'
                      : template.location!.trim(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TransactionFormScreen(
                  draft: TransactionDraft.fromTemplate(template),
                ),
              ),
            ),
            icon: const Icon(Icons.playlist_add_rounded),
            label: const Text('Use template'),
          ),
        ],
      ),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    TransactionTemplate template,
  ) async {
    final controller = TextEditingController(text: template.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename template'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Template name'),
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
    if (newName == null || newName.isEmpty) return;
    await ref.read(templateRepositoryProvider).rename(template.id!, newName);
    ref.read(dataRevisionProvider.notifier).bump();
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    TransactionTemplate template,
  ) async {
    final ok = await showConfirmDialog(
      context,
      title: 'Delete template?',
      message:
          'This removes "${template.name}". Existing transactions are not affected.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!ok || !context.mounted) return;
    await ref.read(templateRepositoryProvider).delete(template.id!);
    ref.read(dataRevisionProvider.notifier).bump();
    if (context.mounted) Navigator.pop(context);
  }
}
