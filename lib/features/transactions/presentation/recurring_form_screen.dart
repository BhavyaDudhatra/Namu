import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/recurring_rule.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../data/payment_mode_repository.dart';

class RecurringFormScreen extends ConsumerStatefulWidget {
  const RecurringFormScreen({super.key, this.existing});
  final RecurringRule? existing;

  @override
  ConsumerState<RecurringFormScreen> createState() =>
      _RecurringFormScreenState();
}

class _RecurringFormScreenState extends ConsumerState<RecurringFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _interval = TextEditingController(text: '1');
  final _description = TextEditingController();
  final _location = TextEditingController();

  int? _entityId;
  TransactionType _type = TransactionType.send;
  String _paymentModeKey = PaymentMode.cash.name;
  RecurrenceFrequency _frequency = RecurrenceFrequency.monthly;
  DateTime _startDate = AppDate.dateOnly(DateTime.now());
  DateTime? _endDate;
  DateTime _nextDueDate = AppDate.dateOnly(DateTime.now());
  bool _autoCreate = false;
  bool _isRecoverable = true;
  bool _isRepayable = false;
  int? _categoryId;
  final Set<int> _tagIds = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _entityId = e.entityId;
      _type = e.type;
      _amount.text = (e.amountPaise / 100).toStringAsFixed(2);
      _paymentModeKey = e.paymentModeKey;
      _frequency = e.frequency;
      _interval.text = e.interval.toString();
      _startDate = e.startDate;
      _endDate = e.endDate;
      _nextDueDate = e.nextDueDate;
      _autoCreate = e.autoCreate;
      _description.text = e.description ?? '';
      _location.text = e.location ?? '';
      _isRecoverable = e.isRecoverable;
      _isRepayable = e.isRepayable;
      _categoryId = e.categoryId;
      _tagIds.addAll(e.tagIds);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _interval.dispose();
    _description.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entities = ref.watch(activeEntitiesProvider);
    final categories = ref.watch(activeCategoriesProvider);
    final tags = ref.watch(activeTagsProvider);
    final customModes = ref.watch(customPaymentModesProvider);
    final isEdit = widget.existing != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? 'Edit recurring rule' : 'Add recurring rule'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<int>(
              initialValue: _entityId,
              decoration: const InputDecoration(labelText: 'Entity'),
              items: (entities.value ?? const [])
                  .map(
                    (e) => DropdownMenuItem(
                      value: e.entity.id,
                      child: Text(e.entity.displayName),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _entityId = v),
              validator: (v) => v == null ? 'Select an entity' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<TransactionType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: TransactionType.values
                  .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                  .toList(),
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Amount (INR)',
                prefixText: '₹ ',
              ),
              validator: (v) {
                final p = Money.parseToPaise(v ?? '');
                if (p == null || p <= 0) return 'Enter a valid amount';
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _paymentModeKey,
              decoration: const InputDecoration(labelText: 'Payment mode'),
              items: buildPaymentModeOptions(customModes.value ?? const [])
                  .map(
                    (m) => DropdownMenuItem(value: m.key, child: Text(m.label)),
                  )
                  .toList(),
              onChanged: (v) =>
                  setState(() => _paymentModeKey = v ?? _paymentModeKey),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RecurrenceFrequency>(
              initialValue: _frequency,
              decoration: const InputDecoration(labelText: 'Frequency'),
              items: RecurrenceFrequency.values
                  .map((f) => DropdownMenuItem(value: f, child: Text(f.label)))
                  .toList(),
              onChanged: (v) => setState(() => _frequency = v ?? _frequency),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _interval,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Interval (every N periods)',
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                if (n == null || n <= 0) return 'Enter 1 or more';
                return null;
              },
            ),
            const SizedBox(height: 12),
            _DateField(
              label: 'Start date',
              value: _startDate,
              onPick: (d) => setState(() {
                _startDate = d;
                if (_nextDueDate.isBefore(_startDate)) {
                  _nextDueDate = _startDate;
                }
              }),
            ),
            const SizedBox(height: 12),
            _DateField(
              label: 'Next due date',
              value: _nextDueDate,
              onPick: (d) => setState(() => _nextDueDate = d),
            ),
            const SizedBox(height: 12),
            _OptionalDateField(
              label: 'End date (optional)',
              value: _endDate,
              onPick: (d) => setState(() => _endDate = d),
              onClear: () => setState(() => _endDate = null),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Auto-create when due'),
              subtitle: const Text(
                'When off, due occurrences wait for your confirmation.',
              ),
              value: _autoCreate,
              onChanged: (v) => setState(() => _autoCreate = v),
            ),
            if (_type == TransactionType.send)
              ObligationOptions(
                firstLabel: 'Recoverable',
                firstDescription: 'I expect to get this money back.',
                secondLabel: 'Non-recoverable',
                secondDescription: 'I do not expect to get this money back.',
                firstSelected: _isRecoverable,
                onChanged: (first) => setState(() => _isRecoverable = first),
              ),
            if (_type == TransactionType.receive)
              ObligationOptions(
                firstLabel: 'Non-repayable',
                firstDescription: 'I do not need to return this money.',
                secondLabel: 'Repayable',
                secondDescription: 'I need to return this money.',
                firstSelected: !_isRepayable,
                onChanged: (first) => setState(() => _isRepayable = !first),
              ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int?>(
              initialValue: _categoryId,
              decoration: const InputDecoration(
                labelText: 'Category (optional)',
              ),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('No category'),
                ),
                ...(categories.value ?? const []).map(
                  (c) =>
                      DropdownMenuItem<int?>(value: c.id, child: Text(c.name)),
                ),
              ],
              onChanged: (v) => setState(() => _categoryId = v),
            ),
            const SizedBox(height: 12),
            Text(
              'Tags (optional)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in (tags.value ?? const []))
                  FilterChip(
                    label: Text(tag.name),
                    selected: _tagIds.contains(tag.id),
                    onSelected: (sel) => setState(() {
                      if (sel) {
                        _tagIds.add(tag.id!);
                      } else {
                        _tagIds.remove(tag.id);
                      }
                    }),
                  ),
                if ((tags.value ?? const []).isEmpty)
                  const Text('No tags yet.'),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
              maxLines: 2,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _location,
              decoration: const InputDecoration(
                labelText: 'Location (optional)',
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving...' : 'Save recurring rule'),
            ),
            const SizedBox(height: 12),
            Text(
              'Missed dates are detected when you open the app or process due items. Each due date creates at most one transaction.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_entityId == null) return;
    final amountPaise = Money.parseToPaise(_amount.text)!;
    final interval = int.parse(_interval.text.trim());
    final repo = ref.read(recurringRepositoryProvider);
    setState(() => _saving = true);
    try {
      if (widget.existing == null) {
        await repo.create(
          entityId: _entityId!,
          type: _type,
          amountPaise: amountPaise,
          paymentModeKey: _paymentModeKey,
          frequency: _frequency,
          interval: interval,
          startDate: _startDate,
          endDate: _endDate,
          nextDueDate: _nextDueDate,
          autoCreate: _autoCreate,
          description: _description.text,
          location: _location.text,
          isRecoverable: _isRecoverable,
          isRepayable: _isRepayable,
          categoryId: _categoryId,
          tagIds: _tagIds.toList(),
        );
      } else {
        await repo.update(
          id: widget.existing!.id!,
          entityId: _entityId!,
          type: _type,
          amountPaise: amountPaise,
          paymentModeKey: _paymentModeKey,
          frequency: _frequency,
          interval: interval,
          startDate: _startDate,
          endDate: _endDate,
          nextDueDate: _nextDueDate,
          status: widget.existing!.status,
          autoCreate: _autoCreate,
          description: _description.text,
          location: _location.text,
          isRecoverable: _isRecoverable,
          isRepayable: _isRepayable,
          categoryId: _categoryId,
          tagIds: _tagIds.toList(),
        );
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onPick,
  });
  final String label;
  final DateTime value;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (picked != null) onPick(AppDate.dateOnly(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today_rounded),
        ),
        child: Text(AppDate.displayDate(value)),
      ),
    );
  }
}

class _OptionalDateField extends StatelessWidget {
  const _OptionalDateField({
    required this.label,
    required this.value,
    required this.onPick,
    required this.onClear,
  });
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? AppDate.dateOnly(DateTime.now()),
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        );
        if (picked != null) onPick(AppDate.dateOnly(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: value == null
              ? const Icon(Icons.calendar_today_rounded)
              : IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClear,
                ),
        ),
        child: Text(
          value == null ? 'No end date' : AppDate.displayDate(value!),
        ),
      ),
    );
  }
}
