import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_date.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

/// Read-only viewer for the on-device audit trail. Entries are append-only
/// and are never editable from here.
class ActivityLogScreen extends ConsumerStatefulWidget {
  const ActivityLogScreen({super.key});

  @override
  ConsumerState<ActivityLogScreen> createState() => _ActivityLogScreenState();
}

class _ActivityLogScreenState extends ConsumerState<ActivityLogScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logs = ref.watch(activityLogProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Activity log')),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: InputDecoration(
                  hintText: 'Search actions or details',
                  prefixIcon: const Icon(Icons.search_rounded, size: 21),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                ),
              ),
            ),
            Expanded(
              child: AsyncView<List<Map<String, Object?>>>(
                value: logs,
                onRetry: () => ref.invalidate(activityLogProvider),
                data: (entries) {
                  final needle = _query.toLowerCase();
                  final visible = needle.isEmpty
                      ? entries
                      : entries.where((entry) {
                          final haystack =
                              '${entry['action'] ?? ''} '
                                      '${entry['description'] ?? ''}'
                                  .toLowerCase();
                          return haystack.contains(needle);
                        }).toList();
                  if (visible.isEmpty) {
                    return EmptyState(
                      icon: Icons.history_rounded,
                      title: _query.isEmpty
                          ? 'No activity yet'
                          : 'No matching activity',
                      message: _query.isEmpty
                          ? 'Changes you make in NAMU are recorded here on '
                                'this device only.'
                          : 'Try a different search.',
                    );
                  }
                  return ListView(
                    padding: pagePadding(context),
                    children: [
                      AppCard(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Column(
                          children: [
                            for (var i = 0; i < visible.length; i++) ...[
                              _ActivityTile(entry: visible[i]),
                              if (i < visible.length - 1)
                                const Divider(height: 1, indent: 16),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({required this.entry});

  final Map<String, Object?> entry;

  IconData _iconFor(String action) {
    if (action.startsWith('transaction.')) return Icons.swap_horiz_rounded;
    if (action.startsWith('entity.')) return Icons.person_outline_rounded;
    if (action.startsWith('settlement.')) return Icons.link_rounded;
    if (action.startsWith('recurring.')) return Icons.repeat_rounded;
    if (action.startsWith('template.')) return Icons.bookmark_border_rounded;
    if (action.startsWith('category.')) return Icons.category_outlined;
    if (action.startsWith('tag.')) return Icons.sell_outlined;
    if (action.startsWith('payment_mode.')) return Icons.payments_outlined;
    if (action.startsWith('reminder.')) return Icons.notifications_outlined;
    return Icons.history_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final action = entry['action'] as String? ?? '';
    final description = (entry['description'] as String?)?.trim();
    final timestamp = DateTime.tryParse(entry['timestamp'] as String? ?? '')
        ?.toLocal();
    final entityId = (entry['entity_id'] as num?)?.toInt();
    final transactionId = (entry['transaction_id'] as num?)?.toInt();
    final refs = [
      if (entityId != null) 'Entity #$entityId',
      if (transactionId != null) 'TX #$transactionId',
    ].join(' • ');
    return ListTile(
      leading: Icon(_iconFor(action)),
      title: Text(
        (description == null || description.isEmpty) ? action : description,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          action,
          if (refs.isNotEmpty) refs,
          if (timestamp != null)
            '${AppDate.displayDate(timestamp)} '
                '${AppDate.displayTime(AppDate.isoTime(timestamp))}',
        ].join(' • '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
