import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../data/payment_mode_repository.dart';

class PaymentModesScreen extends ConsumerWidget {
  const PaymentModesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final custom = ref.watch(customPaymentModesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Payment modes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _SectionTitle('Built-in'),
          const SizedBox(height: 8),
          for (final mode in PaymentMode.values)
            ListTile(
              dense: true,
              leading: Icon(mode.icon, color: AppColors.muted(context)),
              title: Text(mode.label),
              subtitle: const Text('Built-in'),
            ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(child: _SectionTitle('Custom')),
              FilledButton.icon(
                onPressed: () => _create(context, ref),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          custom.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Could not load: $e'),
            ),
            data: (items) {
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No custom payment modes yet. Built-in modes are always available.',
                  ),
                );
              }
              return Column(
                children: [
                  for (final mode in items)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.payments_outlined),
                        title: Text(mode.displayName),
                        subtitle: const Text('Custom mode'),
                        trailing: IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _delete(context, ref, mode),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text(
            'Deleting a custom mode does not change existing transactions; they keep the saved mode name.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.muted(context)),
          ),
        ],
      ),
    );
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New payment mode'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 30,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Mode name',
            hintText: 'e.g. Wallet, Paytm',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !context.mounted) return;
    final name = controller.text.trim();
    if (name.isEmpty) return;
    try {
      await ref.read(paymentModeRepositoryProvider).create(name);
      ref.read(dataRevisionProvider.notifier).bump();
    } catch (e) {
      if (context.mounted) showAppSnackBar(context, '$e', error: true);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    CustomPaymentMode mode,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete payment mode?'),
        content: Text(
          '"${mode.displayName}" will be removed from the custom list. Existing transactions will keep their saved mode.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || mode.id == null || !context.mounted) return;
    await ref.read(paymentModeRepositoryProvider).delete(mode.id!);
    ref.read(dataRevisionProvider.notifier).bump();
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}
