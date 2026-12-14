import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../shared/models/organization.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

/// Manage the optional labels available on transactions. Organization is
/// deliberately decorative: editing or deleting a label never changes money.
class OrganizationScreen extends ConsumerStatefulWidget {
  const OrganizationScreen({super.key});

  @override
  ConsumerState<OrganizationScreen> createState() => _OrganizationScreenState();
}

class _OrganizationScreenState extends ConsumerState<OrganizationScreen> {
  int _tab = 0;

  Future<void> _refresh() async {
    ref.invalidate(categoriesProvider);
    ref.invalidate(activeCategoriesProvider);
    ref.invalidate(tagsProvider);
    ref.read(dataRevisionProvider.notifier).bump();
  }

  Future<void> _add() async {
    if (_tab == 0) {
      await _editCategory(null);
    } else {
      await _editTag(null);
    }
  }

  Future<void> _editCategory(TransactionCategory? existing) async {
    final controller = TextEditingController(text: existing?.name ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'New category' : 'Edit category'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Category name',
            hintText: 'e.g. Rent, Medical, Supplies',
            prefixIcon: Icon(Icons.category_outlined),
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
    if (saved != true || !mounted) return;
    final name = controller.text.trim();
    if (name.isEmpty) {
      showAppSnackBar(context, 'Enter a category name.', error: true);
      return;
    }
    final repo = ref.read(organizationRepositoryProvider);
    try {
      if (existing == null) {
        await repo.createCategory(name);
      } else {
        await repo.updateCategory(
          TransactionCategory(
            id: existing.id,
            name: name,
            colorValue: existing.colorValue,
            isArchived: existing.isArchived,
            createdAt: existing.createdAt,
            updatedAt: DateTime.now(),
          ),
        );
      }
      await _refresh();
      if (mounted) {
        showAppSnackBar(
          context,
          existing == null ? 'Category added.' : 'Category updated.',
        );
      }
    } catch (error) {
      if (mounted) showAppSnackBar(context, '$error', error: true);
    }
  }

  Future<void> _editTag(TransactionTag? existing) async {
    final controller = TextEditingController(text: existing?.name ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(existing == null ? 'New tag' : 'Edit tag'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Tag name',
            hintText: 'e.g. Urgent, Reimbursable',
            prefixIcon: Icon(Icons.sell_outlined),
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
    if (saved != true || !mounted) return;
    final name = controller.text.trim();
    if (name.isEmpty) {
      showAppSnackBar(context, 'Enter a tag name.', error: true);
      return;
    }
    final repo = ref.read(organizationRepositoryProvider);
    try {
      if (existing == null) {
        await repo.createTag(name);
      } else {
        await repo.updateTag(
          TransactionTag(
            id: existing.id,
            name: name,
            colorValue: existing.colorValue,
            createdAt: existing.createdAt,
          ),
        );
      }
      await _refresh();
      if (mounted) {
        showAppSnackBar(
          context,
          existing == null ? 'Tag added.' : 'Tag updated.',
        );
      }
    } catch (error) {
      if (mounted) showAppSnackBar(context, '$error', error: true);
    }
  }

  Future<void> _deleteCategory(TransactionCategory category) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete category?',
      message:
          'Transactions in "${category.displayName}" will become '
          'uncategorized. Amounts and balances are not changed.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed || category.id == null) return;
    try {
      await ref
          .read(organizationRepositoryProvider)
          .deleteCategory(category.id!);
      await _refresh();
      if (mounted) showAppSnackBar(context, 'Category removed.');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '$error', error: true);
    }
  }

  Future<void> _deleteTag(TransactionTag tag) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete tag?',
      message:
          'The "${tag.displayName}" label will be removed from its '
          'transactions. Amounts and balances are not changed.',
      confirmLabel: 'Delete',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed || tag.id == null) return;
    try {
      await ref.read(organizationRepositoryProvider).deleteTag(tag.id!);
      await _refresh();
      if (mounted) showAppSnackBar(context, 'Tag removed.');
    } catch (error) {
      if (mounted) showAppSnackBar(context, '$error', error: true);
    }
  }

  Future<void> _toggleArchive(TransactionCategory category) async {
    if (category.id == null) return;
    try {
      await ref
          .read(organizationRepositoryProvider)
          .updateCategory(
            TransactionCategory(
              id: category.id,
              name: category.name,
              colorValue: category.colorValue,
              isArchived: !category.isArchived,
              createdAt: category.createdAt,
              updatedAt: DateTime.now(),
            ),
          );
      await _refresh();
    } catch (error) {
      if (mounted) showAppSnackBar(context, '$error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    final tags = ref.watch(tagsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories & tags'),
        actions: [
          IconButton(
            tooltip: 'Add label',
            onPressed: _add,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: Text(_tab == 0 ? 'New category' : 'New tag'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 0,
                    label: Text('Categories'),
                    icon: Icon(Icons.category_outlined),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text('Tags'),
                    icon: Icon(Icons.sell_outlined),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (value) =>
                    setState(() => _tab = value.first),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 2),
              child: Text(
                _tab == 0
                    ? 'One category per entry. Archived categories stay on old entries but are hidden from pickers.'
                    : 'Several tags can be attached to one entry. Deleting a tag only removes the label.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
            ),
            Expanded(
              child: _tab == 0
                  ? AsyncView<List<TransactionCategory>>(
                      value: categories,
                      onRetry: () => ref.invalidate(categoriesProvider),
                      data: (data) => data.isEmpty
                          ? const EmptyState(
                              icon: Icons.category_outlined,
                              title: 'No categories yet',
                              message:
                                  'Add a category to group related entries.',
                            )
                          : ListView.separated(
                              padding: pagePadding(context),
                              itemCount: data.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final item = data[index];
                                return AppCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: CircleAvatar(
                                      backgroundColor: Color(
                                        item.colorValue ??
                                            OrganizationColors.forName(
                                              item.name,
                                            ),
                                      ).withValues(alpha: 0.16),
                                      child: Icon(
                                        Icons.category_outlined,
                                        color: Color(
                                          item.colorValue ??
                                              OrganizationColors.forName(
                                                item.name,
                                              ),
                                        ),
                                        size: 19,
                                      ),
                                    ),
                                    title: Text(item.displayName),
                                    subtitle: item.isArchived
                                        ? const Text('Archived')
                                        : null,
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: item.isArchived
                                              ? 'Unarchive'
                                              : 'Archive',
                                          onPressed: () => _toggleArchive(item),
                                          icon: Icon(
                                            item.isArchived
                                                ? Icons.unarchive_outlined
                                                : Icons.archive_outlined,
                                            size: 19,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Edit',
                                          onPressed: () => _editCategory(item),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 19,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete',
                                          onPressed: () =>
                                              _deleteCategory(item),
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 19,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    )
                  : AsyncView<List<TransactionTag>>(
                      value: tags,
                      onRetry: () => ref.invalidate(tagsProvider),
                      data: (data) => data.isEmpty
                          ? const EmptyState(
                              icon: Icons.sell_outlined,
                              title: 'No tags yet',
                              message: 'Add a tag to mark related entries.',
                            )
                          : ListView.separated(
                              padding: pagePadding(context),
                              itemCount: data.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (context, index) {
                                final item = data[index];
                                return AppCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  child: ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: CircleAvatar(
                                      backgroundColor: Color(
                                        item.colorValue ??
                                            OrganizationColors.forName(
                                              item.name,
                                            ),
                                      ).withValues(alpha: 0.16),
                                      child: Icon(
                                        Icons.sell_outlined,
                                        color: Color(
                                          item.colorValue ??
                                              OrganizationColors.forName(
                                                item.name,
                                              ),
                                        ),
                                        size: 19,
                                      ),
                                    ),
                                    title: Text(item.displayName),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Edit',
                                          onPressed: () => _editTag(item),
                                          icon: const Icon(
                                            Icons.edit_outlined,
                                            size: 19,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Delete',
                                          onPressed: () => _deleteTag(item),
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            size: 19,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
