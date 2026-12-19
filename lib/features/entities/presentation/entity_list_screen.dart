import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/ledger_tiles.dart';
import '../../settings/presentation/settings_screen.dart';
import 'contact_import_screen.dart';
import 'entity_detail_screen.dart';
import 'entity_form_screen.dart';

class EntityListScreen extends ConsumerStatefulWidget {
  const EntityListScreen({super.key});

  @override
  ConsumerState<EntityListScreen> createState() => _EntityListScreenState();
}

class _EntityListScreenState extends ConsumerState<EntityListScreen> {
  final TextEditingController _search = TextEditingController();
  EntityType? _type;
  int? _groupId;
  bool _includeArchived = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final args = EntityListArgs(
      type: _type,
      includeArchived: _includeArchived,
      query: _search.text.trim(),
      groupId: _groupId,
    );
    final groups = ref.watch(entityGroupsProvider).value ?? const [];
    final ledgers = ref.watch(entityListProvider(args));
    final strings = AppStrings.of(
      ref.watch(appSettingsProvider).value?.language,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.entities),
        actions: [
          IconButton(
            tooltip: 'Import contacts',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ContactImportScreen()),
            ),
            icon: const Icon(Icons.contacts_outlined),
          ),
          IconButton(
            tooltip: 'Add entity',
            onPressed: _openCreate,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        icon: const Icon(Icons.add_rounded),
        label: Text(strings.addEntity),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search by name, phone or email',
                  prefixIcon: const Icon(Icons.search_rounded, size: 21),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 19),
                        ),
                ),
              ),
            ),
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _FilterChip(
                    label: 'All',
                    selected: _type == null,
                    onTap: () => setState(() => _type = null),
                  ),
                  _FilterChip(
                    label: 'People',
                    icon: Icons.person_rounded,
                    selected: _type == EntityType.person,
                    onTap: () => setState(() => _type = EntityType.person),
                  ),
                  _FilterChip(
                    label: 'Businesses',
                    icon: Icons.storefront_rounded,
                    selected: _type == EntityType.business,
                    onTap: () => setState(() => _type = EntityType.business),
                  ),
                  _FilterChip(
                    label: 'Archived',
                    icon: Icons.archive_outlined,
                    selected: _includeArchived,
                    onTap: () =>
                        setState(() => _includeArchived = !_includeArchived),
                  ),
                  for (final group in groups)
                    _FilterChip(
                      label: group.displayName,
                      icon: Icons.group_outlined,
                      selected: _groupId == group.id,
                      onTap: () => setState(
                        () => _groupId = _groupId == group.id ? null : group.id,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: AsyncView<List<EntityLedger>>(
                value: ledgers,
                onRetry: () => ref.invalidate(entityListProvider(args)),
                data: (data) => RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(entityListProvider(args));
                    await ref.read(entityListProvider(args).future);
                  },
                  child: ListView(
                    padding: pagePadding(context),
                    children: [
                      if (data.isNotEmpty) _TotalsStrip(ledgers: data),
                      if (data.isEmpty)
                        _search.text.trim().isNotEmpty
                            ? EmptyState(
                                icon: Icons.search_off_rounded,
                                title: 'No matching entities',
                                message:
                                    'No account matches "${_search.text.trim()}". '
                                    'Try a different name or phone number.',
                                actionLabel: 'Clear search',
                                onAction: () {
                                  _search.clear();
                                  setState(() {});
                                },
                              )
                            : EmptyState(
                                icon: Icons.groups_rounded,
                                title: 'No entities yet',
                                message:
                                    'Add the people and businesses you send '
                                    'or receive money with. Every balance is '
                                    'calculated from their transactions.',
                                actionLabel: 'Add your first entity',
                                onAction: _openCreate,
                              )
                      else
                        for (final ledger in data)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: AppCard(
                              padding: EdgeInsets.zero,
                              radius: 18,
                              child: EntityTile(
                                ledger: ledger,
                                onTap: () => _openDetail(ledger),
                                trailing: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    MoneyText(
                                      ledger.outstandingPaise.abs(),
                                      color: switch (ledger.status) {
                                        BalanceStatus.toGet =>
                                          AppColors.positive(context),
                                        BalanceStatus.toGive =>
                                          AppColors.negative(context),
                                        BalanceStatus.settled =>
                                          AppColors.muted(context),
                                      },
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 4),
                                    StatusPill(
                                      status: ledger.status,
                                      compact: true,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openCreate() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const EntityFormScreen()));
  }

  void _openDetail(EntityLedger ledger) {
    final id = ledger.entity.id;
    if (id == null) return;
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => EntityDetailScreen(entityId: id)));
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        selected: selected,
        showCheckmark: false,
        avatar: icon == null
            ? null
            : Icon(
                icon,
                size: 15,
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : AppColors.muted(context),
              ),
        label: Text(label),
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _TotalsStrip extends StatelessWidget {
  const _TotalsStrip({required this.ledgers});

  final List<EntityLedger> ledgers;

  @override
  Widget build(BuildContext context) {
    var toGet = 0;
    var toGive = 0;
    for (final ledger in ledgers) {
      if (ledger.outstandingPaise > 0) {
        toGet += ledger.outstandingPaise;
      } else if (ledger.outstandingPaise < 0) {
        toGive += -ledger.outstandingPaise;
      }
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: _StripValue(
                label: 'To get',
                value: toGet,
                color: AppColors.positive(context),
              ),
            ),
            Container(
              width: 1,
              height: 30,
              color: AppColors.lineColor(context),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _StripValue(
                label: 'To give',
                value: toGive,
                color: AppColors.negative(context),
              ),
            ),
            Container(
              width: 1,
              height: 30,
              color: AppColors.lineColor(context),
            ),
            const SizedBox(width: 14),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Accounts',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.muted(context)),
                ),
                const SizedBox(height: 2),
                Text(
                  '${ledgers.length}',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StripValue extends StatelessWidget {
  const _StripValue({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: color, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Money.format(value),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ],
    );
  }
}
