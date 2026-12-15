import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/models/app_settings.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/models/payment_reminder.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

/// Creates or edits a local payment reminder. Reminders never change the
/// ledger balance; they only schedule a local notification.
class ReminderFormScreen extends ConsumerStatefulWidget {
  const ReminderFormScreen({
    super.key,
    this.entityId,
    this.entityName,
    this.existing,
  });

  final int? entityId;
  final String? entityName;
  final ReminderWithEntity? existing;

  @override
  ConsumerState<ReminderFormScreen> createState() => _ReminderFormScreenState();
}

class _ReminderFormScreenState extends ConsumerState<ReminderFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _notes = TextEditingController();

  int? _entityId;
  String _entityName = '';
  EntityType _entityType = EntityType.person;
  DateTime _dueDate = AppDate.today().add(const Duration(days: 7));
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _entityId = widget.entityId ?? existing?.reminder.entityId;
    _entityName = widget.entityName ?? existing?.entityName ?? '';
    if (existing != null) {
      _entityType = existing.entityType;
      _amount.text = Money.toInput(existing.reminder.amountPaise);
      _notes.text = existing.reminder.notes ?? '';
      _dueDate = existing.reminder.dueDate;
    }
    final initialId = _entityId;
    if (existing == null && initialId != null) {
      _loadEntityType(initialId);
    }
  }

  Future<void> _loadEntityType(int id) async {
    try {
      final ledger = await ref.read(entityLedgerProvider(id).future);
      if (ledger != null && mounted) {
        setState(() {
          _entityType = ledger.entity.type;
          _entityName = ledger.entity.displayName;
        });
      }
    } catch (_) {
      // Non-fatal: the picker will show the correct type when re-selected.
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickEntity() async {
    final ledgers = await ref.read(allEntityLedgersProvider.future);
    if (!mounted) return;
    final selected = await showModalBottomSheet<EntityLedger>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ReminderEntityPicker(
        ledgers: ledgers.where((item) => !item.entity.isArchived).toList(),
        selectedId: _entityId,
      ),
    );
    if (selected == null) return;
    setState(() {
      _entityId = selected.entity.id;
      _entityName = selected.entity.displayName;
      _entityType = selected.entity.type;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5, 12, 31),
      helpText: 'Reminder due date',
    );
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final entityId = _entityId;
    if (entityId == null || _entityName.isEmpty) {
      showAppSnackBar(
        context,
        'Choose a person or business first.',
        error: true,
      );
      return;
    }
    final amountPaise = Money.parseToPaise(_amount.text);
    if (amountPaise == null) {
      showAppSnackBar(context, 'Enter a valid amount.', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      final settings =
          ref.read(appSettingsProvider).value ?? const AppSettings();
      final repo = ref.read(reminderRepositoryProvider);
      if (_isEditing) {
        final existing = widget.existing!.reminder;
        await repo.updateReminder(
          reminder: PaymentReminder(
            id: existing.id,
            entityId: entityId,
            amountPaise: amountPaise,
            dueDate: _dueDate,
            notes: _notes.text,
            status: existing.status,
            notificationId: existing.notificationId,
            createdAt: existing.createdAt,
          ),
          entityName: _entityName,
          notificationTime: settings.reminderTime,
        );
      } else {
        await repo.create(
          entityId: entityId,
          entityName: _entityName,
          amountPaise: amountPaise,
          dueDate: _dueDate,
          notes: _notes.text,
          notificationTime: settings.reminderTime,
        );
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(
        context,
        _isEditing ? 'Reminder updated.' : 'Reminder scheduled on this device.',
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not save reminder: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit reminder' : 'New reminder'),
      ),
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
            children: [
              AppCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.notifications_active_outlined,
                      size: 20,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'You will get one local notification on the due date. '
                        'No internet is required and balances are not changed.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.muted(context),
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Entity *',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AppColors.muted(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              AppCard(
                onTap: _pickEntity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    if (_entityId == null)
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: AppColors.muted(context)
                              .withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.person_search_rounded,
                          color: AppColors.muted(context),
                        ),
                      )
                    else
                      EntityAvatar(
                        name: _entityName,
                        type: _entityType,
                        size: 42,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _entityName.isEmpty ? 'Select an entity' : _entityName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.muted(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [AmountInputFormatter()],
                validator: Validators.amount,
                decoration: const InputDecoration(
                  labelText: 'Reminder amount *',
                  prefixText: '₹ ',
                  helperText: 'What you expect to pay or collect',
                  prefixIcon: Icon(Icons.currency_rupee_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              InkWell(
                onTap: _pickDate,
                borderRadius: BorderRadius.circular(14),
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Due date *',
                    prefixIcon: Icon(Icons.event_rounded, size: 20),
                  ),
                  child: Text(
                    '${AppDate.displayDate(_dueDate)}  ·  '
                    '${_dueLabel(_dueDate)}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'e.g. Shop rent for December',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.notes_rounded, size: 20),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.alarm_add_rounded),
                label: Text(_isEditing ? 'Save reminder' : 'Schedule reminder'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _dueLabel(DateTime date) {
    final days = AppDate.daysBetween(AppDate.today(), date);
    if (days == 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    if (days == -1) return 'Yesterday';
    if (days < 0) return '${-days} days ago';
    return 'in $days days';
  }
}

class _ReminderEntityPicker extends StatefulWidget {
  const _ReminderEntityPicker({
    required this.ledgers,
    required this.selectedId,
  });

  final List<EntityLedger> ledgers;
  final int? selectedId;

  @override
  State<_ReminderEntityPicker> createState() => _ReminderEntityPickerState();
}

class _ReminderEntityPickerState extends State<_ReminderEntityPicker> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final filtered = widget.ledgers.where((ledger) {
      if (query.isEmpty) return true;
      return ledger.entity.displayName.toLowerCase().contains(query) ||
          (ledger.entity.phone ?? '').toLowerCase().contains(query);
    }).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.72,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Choose entity',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search by name or phone',
                prefixIcon: Icon(Icons.search_rounded, size: 21),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: filtered.isEmpty
                ? const EmptyState(
                    compact: true,
                    icon: Icons.person_search_rounded,
                    title: 'No entities found',
                    message: 'Create an entity from the Entities tab first.',
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      for (final ledger in filtered)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AppCard(
                            padding: EdgeInsets.zero,
                            radius: 16,
                            borderColor: ledger.entity.id == widget.selectedId
                                ? Theme.of(context).colorScheme.primary
                                : null,
                            child: InkWell(
                              onTap: () => Navigator.of(context).pop(ledger),
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 11,
                                ),
                                child: Row(
                                  children: [
                                    EntityAvatar(
                                      name: ledger.entity.displayName,
                                      type: ledger.entity.type,
                                      size: 40,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        ledger.entity.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                    Text(
                                      ledger.status.shortLabel,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: AppColors.muted(context),
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
