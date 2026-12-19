import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/attachment_service.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

/// Trash for soft-deleted transactions. Restoring reconciles settlement
/// allocations; permanent deletion removes rows and attachment files.
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final deleted = ref.watch(deletedTransactionsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trash'),
        actions: [
          IconButton(
            tooltip: 'Empty trash',
            onPressed: () => _emptyTrash(context, ref),
            icon: const Icon(Icons.delete_forever_outlined),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<LedgerTransaction>>(
          value: deleted,
          onRetry: () => ref.invalidate(deletedTransactionsProvider),
          data: (items) {
            if (items.isEmpty) {
              return const EmptyState(
                icon: Icons.delete_outline_rounded,
                title: 'Trash is empty',
                message:
                    'Deleted transactions land here first. Restore them or '
                    'delete them forever from this screen.',
              );
            }
            return ListView(
              padding: pagePadding(context),
              children: [
                Text(
                  '${items.length} '
                  'entr${items.length == 1 ? 'y' : 'ies'} in trash. '
                  'Trashed entries do not affect balances.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Column(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        _TrashTile(
                          transaction: items[i],
                          onRestore: () => _restore(context, ref, items[i]),
                          onPurge: () => _purge(context, ref, items[i]),
                        ),
                        if (i < items.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _restore(
    BuildContext context,
    WidgetRef ref,
    LedgerTransaction transaction,
  ) async {
    try {
      await ref.read(transactionRepositoryProvider).restore(transaction.id);
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        showAppSnackBar(context, 'Transaction restored.');
      }
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not restore: $error', error: true);
      }
    }
  }

  Future<void> _purge(
    BuildContext context,
    WidgetRef ref,
    LedgerTransaction transaction,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete forever?',
      message:
          'This permanently deletes ${Money.format(transaction.amountPaise)} '
          'for "${transaction.entityName}" and its attachment files. '
          'This cannot be undone.',
      confirmLabel: 'Delete forever',
      destructive: true,
      icon: Icons.delete_forever_outlined,
    );
    if (!confirmed) return;
    try {
      final files = await ref
          .read(transactionRepositoryProvider)
          .purge(transaction.id);
      for (final file in files) {
        await AttachmentService.instance.deleteFile(file.filePath);
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        showAppSnackBar(context, 'Deleted forever.');
      }
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not delete: $error', error: true);
      }
    }
  }

  Future<void> _emptyTrash(BuildContext context, WidgetRef ref) async {
    final items = ref.read(deletedTransactionsProvider).value ?? const [];
    if (items.isEmpty) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Empty trash?',
      message:
          'This permanently deletes ${items.length} '
          'entr${items.length == 1 ? 'y' : 'ies'} and their attachment '
          'files. This cannot be undone.',
      confirmLabel: 'Delete forever',
      destructive: true,
      icon: Icons.delete_forever_outlined,
    );
    if (!confirmed) return;
    try {
      final files = await ref
          .read(transactionRepositoryProvider)
          .purgeAllDeleted();
      for (final file in files) {
        await AttachmentService.instance.deleteFile(file.filePath);
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (context.mounted) {
        showAppSnackBar(context, 'Trash emptied.');
      }
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not empty trash: $error', error: true);
      }
    }
  }
}

class _TrashTile extends StatelessWidget {
  const _TrashTile({
    required this.transaction,
    required this.onRestore,
    required this.onPurge,
  });

  final LedgerTransaction transaction;
  final VoidCallback onRestore;
  final VoidCallback onPurge;

  @override
  Widget build(BuildContext context) {
    final deletedAt = transaction.deletedAt;
    return ListTile(
      leading: Icon(
        transaction.isSend
            ? Icons.north_east_rounded
            : Icons.south_west_rounded,
      ),
      title: Text(
        '${transaction.entityName} • ${Money.format(transaction.amountPaise)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${transaction.type.label} • ${transaction.dateLabel}'
        '${deletedAt == null ? '' : ' • Deleted ${AppDate.displayDate(deletedAt)}'}'
        '${transaction.description?.trim().isNotEmpty == true ? ' • ${transaction.description!.trim()}' : ''}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Restore',
            onPressed: onRestore,
            icon: const Icon(Icons.restore_rounded),
          ),
          IconButton(
            tooltip: 'Delete forever',
            onPressed: onPurge,
            icon: const Icon(Icons.delete_forever_outlined, color: Colors.red),
          ),
        ],
      ),
    );
  }
}
