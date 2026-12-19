import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/providers/app_providers.dart';
import '../../dashboard/data/quick_spend_repository.dart';
import '../data/payment_mode_repository.dart';

/// Opens the full filtering sheet for the transaction history.
Future<void> showTransactionFilterSheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const _TransactionFilterSheet(),
  );
}

class _TransactionFilterSheet extends ConsumerStatefulWidget {
  const _TransactionFilterSheet();

  @override
  ConsumerState<_TransactionFilterSheet> createState() =>
      _TransactionFilterSheetState();
}

class _TransactionFilterSheetState
    extends ConsumerState<_TransactionFilterSheet> {
  TransactionType? _type;
  ObligationFilter _obligation = ObligationFilter.all;
  String? _currencyCode;
  EntityType? _entityType;
  int? _entityId;
  String? _quickSpendDescription;
  String? _createdBy;
  String? _modeKey;
  int? _categoryId;
  int? _tagId;
  DateTime? _dateFrom;
  DateTime? _dateTo;
  TransactionSort _sort = TransactionSort.newest;
  final TextEditingController _min = TextEditingController();
  final TextEditingController _max = TextEditingController();

  @override
  void initState() {
    super.initState();
    final filter = ref.read(transactionFilterProvider);
    _type = filter.transactionType;
    _obligation = filter.obligation;
    _currencyCode = filter.currencyCode;
    _entityType = filter.entityType;
    _entityId = filter.entityId;
    _quickSpendDescription = filter.description;
    _createdBy = filter.createdBy;
    _modeKey = filter.paymentModeKey ?? filter.paymentMode?.name;
    _categoryId = filter.categoryId;
    _tagId = filter.tagId;
    _dateFrom = filter.dateFrom;
    _dateTo = filter.dateTo;
    _sort = filter.sort;
    if (filter.minAmountPaise != null) {
      _min.text = Money.toInput(filter.minAmountPaise!);
    }
    if (filter.maxAmountPaise != null) {
      _max.text = Money.toInput(filter.maxAmountPaise!);
    }
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialDateRange: _dateFrom != null && _dateTo != null
          ? DateTimeRange(start: _dateFrom!, end: _dateTo!)
          : null,
      helpText: 'Filter by date range',
    );
    if (range == null) return;
    setState(() {
      _dateFrom = range.start;
      _dateTo = range.end;
    });
  }

  void _apply() {
    final current = ref.read(transactionFilterProvider);
    ref
        .read(transactionFilterProvider.notifier)
        .set(
          TransactionFilter(
            entityType: _entityType,
            entityId: _entityId,
            description: _quickSpendDescription,
            createdBy: _createdBy,
            transactionType: _type,
            paymentMode: null,
            paymentModeKey: _modeKey,
            categoryId: _categoryId,
            tagId: _tagId,
            dateFrom: _dateFrom,
            dateTo: _dateTo,
            minAmountPaise: Money.parseToPaise(_min.text),
            maxAmountPaise: Money.parseToPaise(_max.text),
            query: current.query,
            obligation: _obligation,
            currencyCode: _currencyCode,
            sort: _sort,
          ),
        );
    Navigator.of(context).pop();
  }

  void _reset() {
    final current = ref.read(transactionFilterProvider);
    ref
        .read(transactionFilterProvider.notifier)
        .set(TransactionFilter(query: current.query));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          Row(
            children: [
              Text(
                'Filter transactions',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Spacer(),
              TextButton(onPressed: _reset, child: const Text('Reset')),
            ],
          ),
          const SizedBox(height: 6),
          _label('Direction'),
          _ChoiceRow<TransactionType?>(
            values: const [null, TransactionType.send, TransactionType.receive],
            selected: _type,
            labelOf: (value) => value?.label ?? 'All',
            onSelected: (value) => setState(() => _type = value),
          ),
          _label('Obligation'),
          _ChoiceRow<ObligationFilter>(
            values: ObligationFilter.values,
            selected: _obligation,
            labelOf: (value) => value.label,
            onSelected: (value) => setState(() => _obligation = value),
          ),
          _label('Currency'),
          _ChoiceRow<String?>(
            values: const [
              null,
              'INR',
              'USD',
              'EUR',
              'GBP',
              'AED',
              'JPY',
              'AUD',
              'CAD',
              'SGD',
            ],
            selected: _currencyCode,
            labelOf: (value) => value ?? 'All',
            onSelected: (value) => setState(() => _currencyCode = value),
          ),
          _label('Entity type'),
          _ChoiceRow<EntityType?>(
            values: const [null, EntityType.person, EntityType.business],
            selected: _entityType,
            labelOf: (value) => value?.pluralLabel ?? 'All',
            onSelected: (value) => setState(() => _entityType = value),
          ),
          _label('Entity'),
          ref
              .watch(allEntityLedgersProvider)
              .when(
                data: (items) {
                  final selectedId =
                      items.any((ledger) => ledger.entity.id == _entityId)
                      ? _entityId
                      : null;
                  return DropdownButtonFormField<int?>(
                    initialValue: selectedId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All entities'),
                      ),
                      for (final ledger in items)
                        DropdownMenuItem<int?>(
                          value: ledger.entity.id,
                          child: Text(
                            ledger.entity.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => _entityId = value),
                  );
                },
                loading: () => const LinearProgressIndicator(minHeight: 2),
                error: (_, _) => const Text('Could not load entities.'),
              ),
          _label('Quick spend item'),
          ref
              .watch(quickSpendsProvider(const QuickSpendListArgs()))
              .when(
                data: (items) {
                  final selected =
                      items.any(
                        (item) => item.description == _quickSpendDescription,
                      )
                      ? _quickSpendDescription
                      : null;
                  return DropdownButtonFormField<String?>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.bolt_outlined, size: 20),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All items'),
                      ),
                      for (final item in items)
                        DropdownMenuItem<String?>(
                          value: item.description,
                          child: Text(
                            item.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _quickSpendDescription = value),
                  );
                },
                loading: () => const LinearProgressIndicator(minHeight: 2),
                error: (_, _) => const Text('Could not load quick spends.'),
              ),
          _label('Created by'),
          ref
              .watch(transactionCreatorsProvider)
              .when(
                data: (items) {
                  final selected = items.contains(_createdBy)
                      ? _createdBy
                      : null;
                  return DropdownButtonFormField<String?>(
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person_pin_outlined, size: 20),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All people'),
                      ),
                      for (final name in items)
                        DropdownMenuItem<String?>(
                          value: name,
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => _createdBy = value),
                  );
                },
                loading: () => const LinearProgressIndicator(minHeight: 2),
                error: (_, _) => const Text('Could not load people.'),
              ),
          _label('Payment mode'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected: _modeKey == null,
                onSelected: (_) => setState(() => _modeKey = null),
              ),
              for (final mode in PaymentMode.values)
                ChoiceChip(
                  label: Text(mode.label),
                  selected: _modeKey == mode.name,
                  onSelected: (_) => setState(() => _modeKey = mode.name),
                ),
              for (final mode
                  in ref.watch(customPaymentModesProvider).value ??
                      const <CustomPaymentMode>[])
                ChoiceChip(
                  label: Text(mode.displayName),
                  selected: _modeKey == mode.displayName,
                  onSelected: (_) =>
                      setState(() => _modeKey = mode.displayName),
                ),
            ],
          ),
          _label('Category'),
          ref
              .watch(categoriesProvider)
              .when(
                data: (items) => DropdownButtonFormField<int?>(
                  initialValue: _categoryId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.category_outlined, size: 20),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All categories'),
                    ),
                    for (final item in items)
                      DropdownMenuItem<int?>(
                        value: item.id,
                        child: Text(item.displayName),
                      ),
                  ],
                  onChanged: (value) => setState(() => _categoryId = value),
                ),
                loading: () => const LinearProgressIndicator(minHeight: 2),
                error: (_, _) => const Text('Could not load categories.'),
              ),
          _label('Tag'),
          ref
              .watch(tagsProvider)
              .when(
                data: (items) => DropdownButtonFormField<int?>(
                  initialValue: _tagId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.sell_outlined, size: 20),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All tags'),
                    ),
                    for (final item in items)
                      DropdownMenuItem<int?>(
                        value: item.id,
                        child: Text(item.displayName),
                      ),
                  ],
                  onChanged: (value) => setState(() => _tagId = value),
                ),
                loading: () => const LinearProgressIndicator(minHeight: 2),
                error: (_, _) => const Text('Could not load tags.'),
              ),
          _label('Date range'),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickRange,
                  icon: const Icon(Icons.calendar_month_outlined, size: 18),
                  label: Text(
                    _dateFrom != null && _dateTo != null
                        ? '${AppDate.displayDate(_dateFrom!)} – '
                              '${AppDate.displayDate(_dateTo!)}'
                        : 'Any date',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (_dateFrom != null || _dateTo != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Clear dates',
                  onPressed: () => setState(() {
                    _dateFrom = null;
                    _dateTo = null;
                  }),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ],
          ),
          _label('Amount range (₹)'),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _min,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [AmountInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Minimum',
                    prefixText: '₹ ',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _max,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [AmountInputFormatter()],
                  decoration: const InputDecoration(
                    labelText: 'Maximum',
                    prefixText: '₹ ',
                  ),
                ),
              ),
            ],
          ),
          _label('Sort by'),
          DropdownButtonFormField<TransactionSort>(
            initialValue: _sort,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.sort_rounded, size: 20),
            ),
            items: [
              for (final sort in TransactionSort.values)
                DropdownMenuItem(value: sort, child: Text(sort.label)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _sort = value);
            },
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _apply,
            icon: const Icon(Icons.filter_alt_rounded),
            label: const Text('Apply filters'),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () {
              ref.read(transactionFilterProvider.notifier).clearAll();
              Navigator.of(context).pop();
            },
            child: const Text('Clear everything'),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: AppColors.muted(context),
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _ChoiceRow<T> extends StatelessWidget {
  const _ChoiceRow({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
  });

  final List<T> values;
  final T selected;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final value in values)
          ChoiceChip(
            label: Text(labelOf(value)),
            selected: value == selected,
            onSelected: (_) => onSelected(value),
          ),
      ],
    );
  }
}
