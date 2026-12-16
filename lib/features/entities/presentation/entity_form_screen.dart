import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

class EntityFormScreen extends ConsumerStatefulWidget {
  const EntityFormScreen({super.key, this.entity});

  final LedgerEntity? entity;

  @override
  ConsumerState<EntityFormScreen> createState() => _EntityFormScreenState();
}

class _EntityFormScreenState extends ConsumerState<EntityFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  final List<TextEditingController> _phones = [];
  int? _groupId;
  late final TextEditingController _email;
  late final TextEditingController _address;
  late final TextEditingController _notes;
  late final TextEditingController _openingAmount;
  late final TextEditingController _creditLimit;

  late EntityType _type;
  late OpeningBalanceType _openingType;
  bool _saving = false;

  bool get _isEditing => widget.entity != null;

  @override
  void initState() {
    super.initState();
    final entity = widget.entity;
    _type = entity?.type ?? EntityType.person;
    _openingType = entity?.openingBalanceType ?? OpeningBalanceType.none;
    _name = TextEditingController(text: entity?.name ?? '');
    _groupId = entity?.groupId;
    final existingPhones = entity?.allPhones ?? const <String>[];
    for (final phone in existingPhones.isEmpty ? [''] : existingPhones) {
      _phones.add(TextEditingController(text: phone));
    }
    _email = TextEditingController(text: entity?.email ?? '');
    _address = TextEditingController(text: entity?.address ?? '');
    _notes = TextEditingController(text: entity?.notes ?? '');
    _openingAmount = TextEditingController(
      text: entity != null && entity.hasOpeningBalance
          ? Money.toInput(entity.openingBalancePaise)
          : '',
    );
    _creditLimit = TextEditingController(
      text: entity?.creditLimitPaise == null
          ? ''
          : Money.toInput(entity!.creditLimitPaise!),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    for (final controller in _phones) {
      controller.dispose();
    }
    _email.dispose();
    _address.dispose();
    _notes.dispose();
    _openingAmount.dispose();
    _creditLimit.dispose();
    super.dispose();
  }

  Widget _groupField(BuildContext context) {
    final groups =
        ref.watch(entityGroupsProvider).value ?? const <EntityGroup>[];
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<int?>(
            initialValue: _groupId,
            decoration: const InputDecoration(
              labelText: 'Group (optional)',
              prefixIcon: Icon(Icons.group_outlined, size: 20),
            ),
            items: [
              const DropdownMenuItem<int?>(
                value: null,
                child: Text('No group'),
              ),
              for (final group in groups)
                DropdownMenuItem<int?>(
                  value: group.id,
                  child: Text(group.displayName),
                ),
            ],
            onChanged: (value) => setState(() => _groupId = value),
          ),
        ),
        TextButton(onPressed: _createGroup, child: const Text('New group')),
      ],
    );
  }

  Future<void> _createGroup() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New group'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Group name',
            hintText: 'e.g. Family, Customers',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    final clean = name?.trim() ?? '';
    if (clean.isEmpty || !mounted) return;
    final id = await ref.read(entityRepositoryProvider).createGroup(clean);
    ref.read(dataRevisionProvider.notifier).bump();
    if (mounted) setState(() => _groupId = id);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_openingType != OpeningBalanceType.none &&
        Money.parseToPaise(_openingAmount.text) == null) {
      _formKey.currentState?.validate();
      return;
    }
    if (_creditLimit.text.trim().isNotEmpty &&
        Money.parseToPaise(_creditLimit.text) == null) {
      _formKey.currentState?.validate();
      return;
    }
    setState(() => _saving = true);
    try {
      final now = DateTime.now();
      final openingPaise = _openingType == OpeningBalanceType.none
          ? 0
          : (Money.parseToPaise(_openingAmount.text) ?? 0);
      final creditLimitPaise = _creditLimit.text.trim().isEmpty
          ? null
          : Money.parseToPaise(_creditLimit.text);
      final existing = widget.entity;
      final phoneValues = <String>[];
      final seenPhones = <String>{};
      for (final controller in _phones) {
        final clean = controller.text.trim();
        if (clean.isNotEmpty && seenPhones.add(clean)) {
          phoneValues.add(clean);
        }
      }
      final entity = LedgerEntity(
        id: existing?.id,
        type: _type,
        name: _name.text.trim(),
        phone: phoneValues.isEmpty ? null : phoneValues.first,
        phones: phoneValues,
        groupId: _groupId,
        email: _email.text.trim().isEmpty ? null : _email.text.trim(),
        address: _address.text.trim().isEmpty ? null : _address.text.trim(),
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        openingBalancePaise: openingPaise,
        openingBalanceType: _openingType,
        creditLimitPaise: creditLimitPaise,
        isArchived: existing?.isArchived ?? false,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      );
      final repo = ref.read(entityRepositoryProvider);
      if (existing == null) {
        final id = await repo.create(entity);
        final created = await repo.getLedger(id);
        ref.read(dataRevisionProvider.notifier).bump();
        if (mounted) Navigator.of(context).pop(created?.entity ?? entity);
      } else {
        await repo.update(entity);
        ref.read(dataRevisionProvider.notifier).bump();
        if (mounted) Navigator.of(context).pop(entity);
      }
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not save: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit entity' : 'Add entity')),
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(
                'Entity type',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              SegmentedButton<EntityType>(
                segments: const [
                  ButtonSegment(
                    value: EntityType.person,
                    label: Text('Person'),
                    icon: Icon(Icons.person_rounded),
                  ),
                  ButtonSegment(
                    value: EntityType.business,
                    label: Text('Business'),
                    icon: Icon(Icons.storefront_rounded),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (selection) {
                  setState(() => _type = selection.first);
                },
                style: ButtonStyle(
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 22),
              _sectionLabel('Basic details'),
              const SizedBox(height: 10),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: _type == EntityType.person
                      ? 'Full name *'
                      : 'Business name *',
                  hintText: _type == EntityType.person
                      ? 'e.g. Rahul Sharma'
                      : 'e.g. Sharma Traders',
                  prefixIcon: Icon(_type.icon, size: 20),
                ),
                validator: Validators.name,
              ),
              const SizedBox(height: 12),
              _groupField(context),
              const SizedBox(height: 12),
              for (var i = 0; i < _phones.length; i++) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _phones[i],
                        keyboardType: TextInputType.phone,
                        textInputAction: TextInputAction.next,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(
                            RegExp(r'[0-9+\-() ]'),
                          ),
                          LengthLimitingTextInputFormatter(20),
                        ],
                        decoration: InputDecoration(
                          labelText: i == 0
                              ? 'Phone (optional)'
                              : 'Phone ${i + 1} (optional)',
                          prefixIcon: const Icon(
                            Icons.phone_outlined,
                            size: 20,
                          ),
                        ),
                        validator: Validators.phone,
                      ),
                    ),
                    if (_phones.length > 1)
                      IconButton(
                        tooltip: 'Remove phone',
                        onPressed: () => setState(() {
                          _phones.removeAt(i).dispose();
                        }),
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              TextButton.icon(
                onPressed: () =>
                    setState(() => _phones.add(TextEditingController())),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add another phone'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Email (optional)',
                  prefixIcon: Icon(Icons.mail_outline_rounded, size: 20),
                ),
                validator: Validators.email,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _address,
                textCapitalization: TextCapitalization.sentences,
                minLines: 2,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Address (optional)',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.location_on_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                textCapitalization: TextCapitalization.sentences,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.notes_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 24),
              _sectionLabel('Opening balance'),
              const SizedBox(height: 4),
              Text(
                'Applied exactly once. Your current balance is always '
                'opening + sent − received.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Column(
                children: [
                  for (final option in OpeningBalanceType.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _OpeningOption(
                        type: option,
                        selected: _openingType == option,
                        onTap: () => setState(() => _openingType = option),
                      ),
                    ),
                ],
              ),
              if (_openingType != OpeningBalanceType.none) ...[
                const SizedBox(height: 6),
                TextFormField(
                  controller: _openingAmount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [AmountInputFormatter()],
                  decoration: InputDecoration(
                    labelText: 'Opening amount *',
                    prefixText: '₹ ',
                    helperText: _openingType == OpeningBalanceType.get
                        ? 'Amount you were owed before using NAMU'
                        : 'Amount you owed before using NAMU',
                  ),
                  validator: (value) {
                    if (_openingType == OpeningBalanceType.none) return null;
                    if (Money.parseToPaise(value ?? '') == null) {
                      return 'Enter a valid amount greater than zero';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 24),
              _sectionLabel('Credit limit (optional)'),
              const SizedBox(height: 4),
              Text(
                'A soft warning ceiling for money expected back. Gifts and '
                'expenses never count toward it, and it never blocks a send.',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _creditLimit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [AmountInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Credit limit (optional)',
                  prefixText: '₹ ',
                  helperText: 'Leave empty for no limit',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) return null;
                  final parsed = Money.parseToPaise(value);
                  if (parsed == null || parsed <= 0) {
                    return 'Enter an amount greater than zero';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 26),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(_isEditing ? 'Save changes' : 'Create entity'),
              ),
              const SizedBox(height: 8),
              Text(
                'Financial history is never deleted automatically. Entities '
                'with transactions are archived instead of erased.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.muted(context), fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) {
    return Text(
      label,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    );
  }
}

class _OpeningOption extends StatelessWidget {
  const _OpeningOption({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final OpeningBalanceType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = switch (type) {
      OpeningBalanceType.none => AppColors.muted(context),
      OpeningBalanceType.get => AppColors.positive(context),
      OpeningBalanceType.give => AppColors.negative(context),
    };
    final icon = switch (type) {
      OpeningBalanceType.none => Icons.remove_circle_outline_rounded,
      OpeningBalanceType.get => Icons.south_west_rounded,
      OpeningBalanceType.give => Icons.north_east_rounded,
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: 0.08)
              : AppColors.card(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? color : AppColors.lineColor(context),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                type.label,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (selected)
              Icon(Icons.check_circle_rounded, size: 19, color: color),
          ],
        ),
      ),
    );
  }
}
