import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/finance_service.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/transaction_template.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/calculator_sheet.dart';
import '../../../shared/widgets/common.dart';
import '../data/payment_mode_repository.dart';

/// Creates or edits a reusable transaction template. A template is saved data
/// only; it never changes a balance and never stores an attachment or a
/// settlement allocation.
class TemplateFormScreen extends ConsumerStatefulWidget {
  const TemplateFormScreen({
    super.key,
    this.existing,
    this.initialDraft,
    this.initialName,
  });

  final TransactionTemplate? existing;
  final TransactionDraft? initialDraft;
  final String? initialName;

  @override
  ConsumerState<TemplateFormScreen> createState() => _TemplateFormScreenState();
}

class _TemplateFormScreenState extends ConsumerState<TemplateFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();

  int? _entityId;
  TransactionType _type = TransactionType.send;
  String _paymentModeKey = PaymentMode.cash.name;
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  bool _isRecoverable = true;
  bool _isRepayable = false;
  int? _categoryId;
  final Set<int> _tagIds = {};
  DateTime? _dueDate;
  DateTime? _expectedReturnDate;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final draft = widget.initialDraft;
    if (existing != null) {
      _name.text = existing.name;
      _entityId = existing.entityId;
      _type = existing.type;
      _amount.text = Money.toInput(existing.amountPaise);
      _paymentModeKey = existing.paymentModeKey;
      _time = _timeOfDayFromIso(existing.transactionTime) ?? _time;
      _isRecoverable = existing.isRecoverable;
      _isRepayable = existing.isRepayable;
      _dueDate = existing.dueDate;
      _expectedReturnDate = existing.expectedReturnDate;
      _categoryId = existing.categoryId;
      _tagIds.addAll(existing.tagIds);
      _description.text = existing.description ?? '';
      _location.text = existing.location ?? '';
    } else if (draft != null) {
      _name.text = widget.initialName ?? '';
      _entityId = draft.entityId;
      _type = draft.type;
      _amount.text = Money.toInput(draft.amountPaise);
      _paymentModeKey = draft.paymentModeKey;
      _time = _timeOfDayFromIso(draft.time) ?? _time;
      _isRecoverable = draft.isRecoverable;
      _isRepayable = draft.isRepayable;
      _dueDate = draft.dueDate;
      _expectedReturnDate = draft.expectedReturnDate;
      _categoryId = draft.categoryId;
      _tagIds.addAll(draft.tagIds);
      _description.text = draft.description ?? '';
      _location.text = draft.location ?? '';
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _description.dispose();
    _location.dispose();
    super.dispose();
  }

  static TimeOfDay? _timeOfDayFromIso(String value) {
    final parts = value.split(':');
    final hour = parts.isEmpty ? null : int.tryParse(parts.first);
    final minute = parts.length > 1 ? int.tryParse(parts[1]) : 0;
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  @override
  Widget build(BuildContext context) {
    final entities = ref.watch(activeEntitiesProvider);
    final categories = ref.watch(activeCategoriesProvider);
    final tags = ref.watch(activeTagsProvider);
    final customModes = ref.watch(customPaymentModesProvider);
    final isEdit = widget.existing != null;

    return Scaffold(
      appBar: AppBar(title: Text(isEdit ? 'Edit template' : 'Add template')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Template name',
                hintText: 'e.g. Monthly electricity bill',
              ),
              maxLength: 80,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Enter a template name' : null,
            ),
            const SizedBox(height: 8),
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
              onChanged: (value) => setState(() => _entityId = value),
              validator: (value) => value == null ? 'Select an entity' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<TransactionType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Type'),
              items: TransactionType.values
                  .map((t) => DropdownMenuItem(value: t, child: Text(t.label)))
                  .toList(),
              onChanged: (value) => setState(() {
                _type = value ?? _type;
                if (_type == TransactionType.receive) _isRecoverable = true;
                if (_type == TransactionType.send) _isRepayable = false;
              }),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Amount (INR)',
                prefixText: '\u20B9 ',
                suffixIcon: IconButton(
                  tooltip: 'Calculator',
                  onPressed: _openCalculator,
                  icon: const Icon(Icons.calculate_outlined, size: 22),
                ),
              ),
              validator: (value) {
                final paise = Money.parseToPaise(value ?? '');
                if (paise == null || paise <= 0) {
                  return 'Enter a valid amount';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _paymentModeKey,
              decoration: const InputDecoration(labelText: 'Payment mode'),
              items: buildPaymentModeOptions(customModes.value ?? const [])
                  .map(
                    (mode) => DropdownMenuItem(
                      value: mode.key,
                      child: Text(mode.label),
                    ),
                  )
                  .toList(),
              onChanged: (value) =>
                  setState(() => _paymentModeKey = value ?? _paymentModeKey),
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Default time',
                suffixIcon: Icon(Icons.schedule_rounded),
              ),
              child: InkWell(
                onTap: _pickTime,
                child: Text(_time.format(context)),
              ),
            ),
            if (_type == TransactionType.send) ...[
              const SizedBox(height: 8),
              ObligationOptions(
                firstLabel: 'Recoverable',
                firstDescription: 'I expect to get this money back.',
                secondLabel: 'Non-recoverable',
                secondDescription: 'I do not expect to get this money back.',
                firstSelected: _isRecoverable,
                onChanged: (first) => setState(() => _isRecoverable = first),
              ),
            ],
            if (_type == TransactionType.receive) ...[
              const SizedBox(height: 8),
              ObligationOptions(
                firstLabel: 'Non-repayable',
                firstDescription: 'I do not need to return this money.',
                secondLabel: 'Repayable',
                secondDescription: 'I need to return this money.',
                firstSelected: !_isRepayable,
                onChanged: (first) => setState(() => _isRepayable = !first),
              ),
            ],
            if ((_type == TransactionType.send && _isRecoverable) ||
                (_type == TransactionType.receive && _isRepayable)) ...[
              _OptionalDateField(
                label: 'Default due date (optional)',
                value: _dueDate,
                onPick: (value) => setState(() => _dueDate = value),
                onClear: () => setState(() => _dueDate = null),
              ),
              const SizedBox(height: 12),
              _OptionalDateField(
                label: 'Default expected return (optional)',
                value: _expectedReturnDate,
                onPick: (value) => setState(() => _expectedReturnDate = value),
                onClear: () => setState(() => _expectedReturnDate = null),
              ),
            ],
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
                  (category) => DropdownMenuItem<int?>(
                    value: category.id,
                    child: Text(category.displayName),
                  ),
                ),
              ],
              onChanged: (value) => setState(() => _categoryId = value),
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
                    label: Text(tag.displayName),
                    selected: _tagIds.contains(tag.id),
                    onSelected: (selected) => setState(() {
                      if (selected && tag.id != null) {
                        _tagIds.add(tag.id!);
                      } else {
                        _tagIds.remove(tag.id);
                      }
                    }),
                  ),
                if ((tags.value ?? const []).isEmpty)
                  const Text('No tags yet. Add them from Settings.'),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(labelText: 'Notes (optional)'),
              maxLines: 2,
              maxLength: 200,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _location,
              decoration: const InputDecoration(
                labelText: 'Location (optional)',
              ),
              maxLength: 120,
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(
                _saving
                    ? 'Saving...'
                    : isEdit
                    ? 'Save changes'
                    : 'Save template',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Templates store inputs only. Using one always opens a fresh '
              'transaction that you can edit before saving. Nothing is '
              'recorded in your ledger until you save that transaction.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: 'Default transaction time',
    );
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _openCalculator() async {
    final minor = await showCalculatorSheet(
      context,
      toMinor: (major) => FinanceService.instance.toMinorUnits(major, 'INR'),
      formatMinor: (value) => Money.format(value),
    );
    if (minor == null || !mounted) return;
    setState(() => _amount.text = Money.toInput(minor));
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_entityId == null) return;
    final amountPaise = Money.parseToPaise(_amount.text);
    if (amountPaise == null || amountPaise <= 0) return;
    final time = AppDate.isoTime(
      DateTime(2000, 1, 1, _time.hour, _time.minute),
    );
    final repo = ref.read(templateRepositoryProvider);
    setState(() => _saving = true);
    try {
      if (widget.existing == null) {
        await repo.create(
          name: _name.text,
          entityId: _entityId!,
          type: _type,
          amountPaise: amountPaise,
          paymentModeKey: _paymentModeKey,
          transactionTime: time,
          description: _description.text,
          location: _location.text,
          isRecoverable: _isRecoverable,
          isRepayable: _isRepayable,
          dueDate: _dueDate,
          expectedReturnDate: _expectedReturnDate,
          categoryId: _categoryId,
          tagIds: _tagIds.toList(),
        );
      } else {
        await repo.update(
          id: widget.existing!.id!,
          name: _name.text,
          entityId: _entityId!,
          type: _type,
          amountPaise: amountPaise,
          paymentModeKey: _paymentModeKey,
          transactionTime: time,
          description: _description.text,
          location: _location.text,
          isRecoverable: _isRecoverable,
          isRepayable: _isRepayable,
          dueDate: _dueDate,
          expectedReturnDate: _expectedReturnDate,
          categoryId: _categoryId,
          tagIds: _tagIds.toList(),
        );
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not save template: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: value == null
            ? const Icon(Icons.calendar_today_rounded)
            : IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: onClear,
              ),
      ),
      child: InkWell(
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: value ?? AppDate.today(),
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (picked != null) onPick(AppDate.dateOnly(picked));
        },
        child: Text(value == null ? 'None' : AppDate.displayDate(value!)),
      ),
    );
  }
}
