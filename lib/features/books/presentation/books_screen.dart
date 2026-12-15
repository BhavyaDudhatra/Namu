import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/models/book.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

/// Lists ledger books and switches between them. Each book is a fully
/// separate on-device database; switching never merges or moves data.
class BooksScreen extends ConsumerWidget {
  const BooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(booksProvider);
    final active = ref.watch(activeBookProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My books'),
        actions: [
          IconButton(
            tooltip: 'New book',
            onPressed: () => _create(context, ref),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New book'),
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<LedgerBook>>(
          value: books,
          onRetry: () => ref.invalidate(booksProvider),
          data: (items) => ListView(
            padding: pagePadding(context),
            children: [
              Text(
                'Each book is a separate ledger on this device. Backups '
                'always cover the currently open book.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      ListTile(
                        leading: Icon(
                          active?.id == items[i].id
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                        ),
                        title: Text(items[i].displayName),
                        subtitle: Text(
                          items[i].isDefault
                              ? 'Default book'
                              : 'Created ${items[i].createdAt.day}-${items[i].createdAt.month}-${items[i].createdAt.year}',
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Book actions',
                          onSelected: (value) {
                            if (value == 'rename') {
                              _rename(context, ref, items[i]);
                            } else if (value == 'delete') {
                              _delete(context, ref, items[i]);
                            }
                          },
                          itemBuilder: (context) => [
                            const PopupMenuItem(
                              value: 'rename',
                              child: Text('Rename'),
                            ),
                            if (!items[i].isDefault)
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete forever'),
                              ),
                          ],
                        ),
                        onTap: () => _switch(context, ref, items[i]),
                      ),
                      if (i < items.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _switch(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final active = ref.read(activeBookProvider).value;
    if (active?.id == book.id) return;
    await ref.read(booksRepositoryProvider).switchTo(book);
    ref.read(dataRevisionProvider.notifier).bump();
    ref.invalidate(booksProvider);
    ref.invalidate(activeBookProvider);
    await ref.read(appSettingsProvider.notifier).reload();
    if (context.mounted) {
      showAppSnackBar(context, 'Opened "${book.displayName}".');
      Navigator.of(context).pop();
    }
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await _askName(
      context,
      title: 'New book',
      hint: 'e.g. Business',
    );
    if (name == null || !context.mounted) return;
    try {
      final book = await ref.read(booksRepositoryProvider).create(name);
      ref.invalidate(booksProvider);
      if (!context.mounted) return;
      await _switch(context, ref, book);
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not create book: $error', error: true);
      }
    }
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final name = await _askName(
      context,
      title: 'Rename book',
      hint: book.displayName,
      initial: book.displayName,
    );
    if (name == null || !context.mounted) return;
    await ref.read(booksRepositoryProvider).rename(book.id, name);
    ref.invalidate(booksProvider);
    ref.invalidate(activeBookProvider);
    ref.read(dataRevisionProvider.notifier).bump();
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${book.displayName}" forever?',
      message:
          'This permanently deletes this book and every entry in it. '
          'Other books are not affected. This cannot be undone.',
      confirmLabel: 'Delete forever',
      destructive: true,
      icon: Icons.delete_forever_outlined,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(booksRepositoryProvider).deleteBook(book.id);
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      await ref.read(appSettingsProvider.notifier).reload();
      if (context.mounted) {
        showAppSnackBar(context, 'Book deleted.');
      }
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not delete book: $error', error: true);
      }
    }
  }

  Future<String?> _askName(
    BuildContext context, {
    required String title,
    required String hint,
    String initial = '',
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(labelText: 'Book name', hintText: hint),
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
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }
}
