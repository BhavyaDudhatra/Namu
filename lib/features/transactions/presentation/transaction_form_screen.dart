import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/services/attachment_service.dart';
import '../../../core/services/currency_service.dart';
import '../../../core/services/finance_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/validators.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/organization.dart';
import '../../../shared/models/transaction_template.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/calculator_sheet.dart';
import '../../../shared/widgets/common.dart';
import '../../entities/presentation/entity_form_screen.dart';
import '../data/payment_mode_repository.dart';
import 'organization_screen.dart';

class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({
    super.key,
    this.initialType,
    this.initialEntityId,
    this.transactionId,
    this.draft,
  });

  final TransactionType? initialType;
  final int? initialEntityId;
  final int? transactionId;

  /// Prefill for a template or Quick Repeat. This always creates a new,
  /// independent transaction; it never carries an old id or attachment.
  final TransactionDraft? draft;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _location = TextEditingController();

  late TransactionType _type;
  String _paymentModeKey = PaymentMode.cash.name;
  DateTime _date = AppDate.today();
  TimeOfDay _time = TimeOfDay.now();
  EntityLedger? _selected;
  int? _entityId;
  List<TransactionAttachment> _attachments = [];
  final List<TransactionAttachment> _removedAttachments = [];
  bool _loading = false;
  bool _saving = false;
  bool _saved = false;

  /// When sending: will this money be returned? If false, it won't affect balance.
  bool _expectReturn = true;

  /// When receiving: is this borrowed money that must be repaid?
  bool _needToRepay = false;

  String _currencyCode = 'INR';
  int? _currencyRateMicro;
  Map<String, double> _rates = CurrencyService.fallbackRates;
  bool _ratesStale = true;

  DateTime? _dueDate;
  DateTime? _expectedReturnDate;

  int? _categoryId;
  String? _categoryName;
  List<int> _tagIds = [];
  List<String> _tagNames = [];

  bool get _isEditing => widget.transactionId != null;

  bool get _isObligationPrincipal =>
      (_type == TransactionType.send && _expectReturn) ||
      (_type == TransactionType.receive && _needToRepay);

  @override
  void initState() {
    super.initState();
    _type = widget.draft?.type ?? widget.initialType ?? TransactionType.send;
    _initialize();
  }

  Future<void> _initialize() async {
    unawaited(_loadRates());
    if (widget.transactionId != null) {
      setState(() => _loading = true);
      try {
        final transaction = await ref
            .read(transactionRepositoryProvider)
            .getById(widget.transactionId!);
        if (transaction != null) {
          _type = transaction.type;
          _paymentModeKey = transaction.paymentModeStorageKey;
          _date = transaction.date;
          final parts = transaction.time.split(':');
          _time = TimeOfDay(
            hour: int.tryParse(parts.first) ?? 0,
            minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
          );
          _currencyCode = transaction.currencyCode;
          _currencyRateMicro = transaction.currencyRateMicro;
          _amount.text =
              transaction.isForeignCurrency &&
                  transaction.originalAmountMinor != null
              ? _minorToInput(
                  transaction.originalAmountMinor!,
                  transaction.currencyCode,
                )
              : Money.toInput(transaction.amountPaise);
          _description.text = transaction.description ?? '';
          _location.text = transaction.location ?? '';
          _attachments = [...transaction.attachments];
          _entityId = transaction.entityId;
          _expectReturn = transaction.isRecoverable;
          _needToRepay = transaction.isRepayable;
          _dueDate = transaction.dueDate;
          _expectedReturnDate = transaction.expectedReturnDate;
          _selected = await ref.read(
            entityLedgerProvider(transaction.entityId).future,
          );
          _categoryId = transaction.categoryId;
          _categoryName = transaction.categoryName;
          _tagIds = transaction.tags
              .where((tag) => tag.id != null)
              .map((tag) => tag.id!)
              .toList();
          _tagNames = transaction.tags.map((tag) => tag.displayName).toList();
        }
      } catch (error) {
        if (mounted) {
          showAppSnackBar(
            context,
            'Could not load this transaction: $error',
            error: true,
          );
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
      return;
    }

    final draft = widget.draft;
    if (draft != null) {
      _type = draft.type;
      _paymentModeKey = draft.paymentModeKey;
      _date = draft.date;
      _time = _timeOfDayFromIso(draft.time) ?? TimeOfDay.now();
      _currencyCode = draft.currencyCode;
      _currencyRateMicro = draft.currencyRateMicro;
      _amount.text =
          draft.currencyCode != 'INR' && draft.originalAmountMinor != null
          ? _minorToInput(draft.originalAmountMinor!, draft.currencyCode)
          : Money.toInput(draft.amountPaise);
      // Prefilled amounts are fully selected so typing replaces them.
      _amount.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _amount.text.length,
      );
      _description.text = draft.description ?? '';
      _location.text = draft.location ?? '';
      _expectReturn = draft.type == TransactionType.send && draft.isRecoverable;
      _needToRepay = draft.type == TransactionType.receive && draft.isRepayable;
      _dueDate = draft.dueDate;
      _expectedReturnDate = draft.expectedReturnDate;
      _categoryId = draft.categoryId;
      _categoryName = draft.categoryName;
      _tagIds = List<int>.from(draft.tagIds);
      _tagNames = List<String>.from(draft.tagNames);
      _entityId = draft.entityId;
      if (draft.entityId != null) {
        try {
          _selected = await ref.read(
            entityLedgerProvider(draft.entityId!).future,
          );
        } catch (_) {
          _selected = null;
        }
      }
      if (mounted) setState(() {});
      return;
    }

    if (widget.initialEntityId != null) {
      _entityId = widget.initialEntityId;
      _selected = await ref.read(
        entityLedgerProvider(widget.initialEntityId!).future,
      );
      if (mounted) setState(() {});
    }
  }

  static TimeOfDay? _timeOfDayFromIso(String value) {
    final parts = value.split(':');
    if (parts.isEmpty) return null;
    final hour = int.tryParse(parts.first);
    final minute = parts.length > 1 ? int.tryParse(parts[1]) : 0;
    if (hour == null || minute == null) return null;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
    return TimeOfDay(hour: hour, minute: minute);
  }

  static String _minorToInput(int minor, String code) {
    if (FinanceService.minorUnitExponent(code) == 0) return minor.toString();
    return Money.toInput(minor);
  }

  static int? _parseMinor(String raw, String code) {
    if (FinanceService.minorUnitExponent(code) == 0) {
      final cleaned = raw.trim().replaceAll(',', '').replaceAll(' ', '');
      final value = int.tryParse(cleaned);
      return (value == null || value <= 0) ? null : value;
    }
    return Money.parseToPaise(raw);
  }

  String _foreignPreview() {
    final minor = _parseMinor(_amount.text, _currencyCode);
    final rate = _rates[_currencyCode];
    if (minor == null || rate == null) {
      return 'Exchange rate unavailable for $_currencyCode.';
    }
    final converted = FinanceService.instance.convertToInrPaise(
      foreignMinorAmount: minor,
      rateMicro: CurrencyService.rateMicroFor(_currencyCode, _rates),
    );
    return '\u2248 ${Money.format(converted)} INR \u2022 '
        '1 $_currencyCode = \u20B9${rate.toStringAsFixed(2)}'
        '${_ratesStale ? ' (cached rates)' : ''}';
  }

  int? get _rateMicroNow {
    if (_currencyCode == 'INR') return null;
    try {
      return CurrencyService.rateMicroFor(_currencyCode, _rates);
    } catch (_) {
      return _currencyRateMicro;
    }
  }

  Future<void> _openCalculator() async {
    final minor = await showCalculatorSheet(
      context,
      toMinor: (major) =>
          FinanceService.instance.toMinorUnits(major, _currencyCode),
      formatMinor: (value) => Money.formatForCurrency(value, _currencyCode),
    );
    if (minor == null || !mounted) return;
    setState(() => _amount.text = _minorToInput(minor, _currencyCode));
  }

  Future<void> _loadRates() async {
    try {
      final rates = await CurrencyService(ref.read(settingsRepositoryProvider))
          .currentRates();
      if (!mounted) return;
      setState(() {
        _rates = rates.inrPerUnit;
        _ratesStale = rates.stale;
      });
    } catch (_) {
      // Fallback rates remain in place; saving stays possible offline.
    }
  }

  @override
  void dispose() {
    if (!_saved) {
      for (final attachment in _attachments) {
        if (attachment.id == null) {
          AttachmentService.instance.deleteFile(attachment.filePath);
        }
      }
    }
    _amount.dispose();
    _description.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _pickEntity() async {
    final selected = await showModalBottomSheet<EntityLedger>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _EntityPickerSheet(
        selectedId: _entityId,
        onCreate: () => _createEntity(),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _selected = selected;
      _entityId = selected.entity.id;
    });
  }

  Future<EntityLedger?> _createEntity() async {
    final created = await Navigator.of(context).push<LedgerEntity>(
      MaterialPageRoute(builder: (_) => const EntityFormScreen()),
    );
    final id = created?.id;
    if (id == null) return null;
    return ref.read(entityRepositoryProvider).getLedger(id);
  }

  Future<void> _syncOrganizationLabels() async {
    final repo = ref.read(organizationRepositoryProvider);
    final category = _categoryId == null
        ? null
        : await repo.category(_categoryId!);
    final tags = await repo.tags();
    if (!mounted) return;
    setState(() {
      _categoryName = category?.displayName;
      _tagNames = tags
          .where((tag) => _tagIds.contains(tag.id))
          .map((tag) => tag.displayName)
          .toList();
    });
  }

  Future<void> _pickCategory() async {
    final categories = await ref.read(activeCategoriesProvider.future);
    if (!mounted) return;
    final result = await showModalBottomSheet<({int? id, bool manage})>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Row(
                children: [
                  Text(
                    'Choose a category',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(context, (id: _categoryId, manage: true)),
                    child: const Text('Manage'),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.category_outlined),
              title: const Text('Uncategorized'),
              selected: _categoryId == null,
              onTap: () => Navigator.pop(context, (id: null, manage: false)),
            ),
            for (final category in categories)
              ListTile(
                leading: Icon(
                  Icons.category_outlined,
                  color: Color(
                    category.colorValue ??
                        OrganizationColors.forName(category.name),
                  ),
                ),
                title: Text(category.displayName),
                selected: _categoryId == category.id,
                onTap: () =>
                    Navigator.pop(context, (id: category.id, manage: false)),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (result == null) return;
    if (result.manage) {
      if (!mounted) return;
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const OrganizationScreen()));
      return;
    }
    setState(() => _categoryId = result.id);
    await _syncOrganizationLabels();
  }

  Future<void> _pickTags() async {
    final allTags = await ref.read(tagsProvider.future);
    if (!mounted) return;
    var selected = {..._tagIds};
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateSheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Row(
                  children: [
                    Text(
                      'Tags',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Manage'),
                    ),
                  ],
                ),
              ),
              if (allTags.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No tags yet. Use Manage to add one.'),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final tag in allTags)
                        CheckboxListTile(
                          value: selected.contains(tag.id),
                          title: Text(tag.displayName),
                          secondary: Icon(
                            Icons.sell_outlined,
                            color: Color(
                              tag.colorValue ??
                                  OrganizationColors.forName(tag.name),
                            ),
                          ),
                          onChanged: (value) => setStateSheet(() {
                            if (value == true) {
                              if (tag.id != null) selected.add(tag.id!);
                            } else {
                              selected.remove(tag.id);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => setStateSheet(() => selected.clear()),
                      child: const Text('Clear'),
                    ),
                    const Spacer(),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true) {
      setState(() => _tagIds = selected.toList());
      await _syncOrganizationLabels();
      return;
    }
    if (!mounted) return;
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const OrganizationScreen()));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 2, 12, 31),
      helpText: 'Transaction date',
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time,
      helpText: 'Transaction time',
    );
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _pickDueDate({required bool isExpected}) async {
    final initial = isExpected
        ? (_expectedReturnDate ?? _dueDate ?? _date)
        : (_dueDate ?? _date);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: isExpected
          ? (_type == TransactionType.receive
                ? 'Expected repayment date'
                : 'Expected return date')
          : 'Due date',
    );
    if (picked == null) return;
    setState(() {
      if (isExpected) {
        _expectedReturnDate = picked;
      } else {
        _dueDate = picked;
      }
    });
  }

  Future<void> _addAttachment({required bool imageOnly}) async {
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: imageOnly ? 'Select receipt image' : 'Select attachment',
        type: imageOnly ? FileType.image : FileType.custom,
        allowedExtensions: imageOnly
            ? null
            : const [
                'jpg',
                'jpeg',
                'png',
                'webp',
                'pdf',
                'doc',
                'docx',
                'xls',
                'xlsx',
                'txt',
              ],
      );
      final path = file?.path;
      if (path == null) return;
      final attachment = await AttachmentService.instance.importFile(
        sourcePath: path,
        originalName: file!.name,
      );
      if (attachment == null) {
        if (mounted) {
          showAppSnackBar(context, 'Could not copy that file.', error: true);
        }
        return;
      }
      if (mounted) setState(() => _attachments.add(attachment));
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not add attachment: $error',
          error: true,
        );
      }
    }
  }

  Future<void> _takePhoto() async {
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        maxWidth: 2200,
        maxHeight: 2200,
      );
      if (photo == null) return;
      final attachment = await AttachmentService.instance.importFile(
        sourcePath: photo.path,
        originalName: photo.name.isNotEmpty
            ? photo.name
            : 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (attachment == null) {
        if (mounted) {
          showAppSnackBar(context, 'Could not save that photo.', error: true);
        }
        return;
      }
      if (mounted) setState(() => _attachments.add(attachment));
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not open camera: $error', error: true);
      }
    }
  }

  void _removeAttachment(TransactionAttachment attachment) {
    setState(() {
      _attachments.remove(attachment);
      if (attachment.id == null) {
        AttachmentService.instance.deleteFile(attachment.filePath);
      } else {
        _removedAttachments.add(attachment);
      }
    });
  }

  /// Warns (without blocking) when a recoverable send would exceed the
  /// entity's soft credit limit. The user explicitly acknowledges to continue.
  Future<bool> _confirmCreditLimitIfNeeded(
    int entityId,
    int amountPaise,
  ) async {
    if (_type != TransactionType.send || !_expectReturn) return true;
    final selected = _selected;
    final ledger = selected != null && selected.entity.id == entityId
        ? selected
        : await ref.read(entityLedgerProvider(entityId).future);
    if (ledger == null) return true;
    final limit = ledger.entity.creditLimitPaise;
    if (limit == null || limit <= 0) return true;

    final finance = FinanceService.instance;
    final current = await ref.read(entityOverdueProvider(entityId).future);
    var projected = current?.outstandingPaise ?? 0;
    if (_isEditing) {
      final existing = await ref
          .read(transactionRepositoryProvider)
          .getById(widget.transactionId!);
      if (existing != null &&
          existing.type == TransactionType.send &&
          existing.isRecoverable) {
        var allocated = 0;
        final exposures = current?.exposures;
        if (exposures != null) {
          for (final exposure in exposures) {
            if (exposure.id == existing.id) {
              allocated = exposure.allocatedPaise;
              break;
            }
          }
        }
        projected -= finance.remainingPaise(
          originalPaise: existing.amountPaise,
          allocatedPaise: allocated,
        );
      }
    }
    projected = projected > 0 ? projected : 0;
    projected += amountPaise;

    final status = finance.creditLimitStatus(
      outstandingPaise: projected,
      creditLimitPaise: limit,
    );
    if (!status.isExceeded || !mounted) return true;

    return showConfirmDialog(
      context,
      title: 'Credit limit exceeded',
      message:
          'This send would put ${ledger.entity.displayName} at '
          '${Money.format(projected)} against a ${Money.format(limit)} limit '
          '(${Money.format(status.exceededPaise)} over). You can still '
          'continue — this is only a warning.',
      confirmLabel: 'Continue anyway',
      destructive: true,
      icon: Icons.credit_card_off_outlined,
    );
  }

  /// Warns (without blocking) when a very similar live entry already exists
  /// for this entity, amount and date — a common accidental double entry.
  Future<bool> _confirmDuplicateIfNeeded(int entityId, int amountPaise) async {
    final matches = await ref
        .read(transactionRepositoryProvider)
        .findLikelyDuplicates(
          entityId: entityId,
          type: _type,
          amountPaise: amountPaise,
          date: _date,
          description: _description.text,
          excludeId: _isEditing ? widget.transactionId : null,
        );
    if (matches.isEmpty || !mounted) return true;
    final first = matches.first;
    return showConfirmDialog(
      context,
      title: 'Possible duplicate entry',
      message:
          'A similar ${_type.label.toLowerCase()} of '
          '${Money.format(amountPaise)} for ${first.entityName} already '
          'exists on ${AppDate.displayDate(first.date)}'
          '${first.description?.trim().isNotEmpty == true ? ' ("${first.description!.trim()}")' : ''}. '
          'Save anyway if this is a separate entry.',
      confirmLabel: 'Save anyway',
      destructive: true,
      icon: Icons.warning_amber_rounded,
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final entityId = _entityId;
    if (entityId == null) {
      showAppSnackBar(
        context,
        'Choose a person or business first.',
        error: true,
      );
      return;
    }
    final int amountPaise;
    final int? originalAmountMinor;
    final int? currencyRateMicro;
    if (_currencyCode == 'INR') {
      final parsed = Money.parseToPaise(_amount.text);
      if (parsed == null) {
        showAppSnackBar(context, 'Enter a valid amount.', error: true);
        return;
      }
      amountPaise = parsed;
      originalAmountMinor = null;
      currencyRateMicro = null;
    } else {
      final minor = _parseMinor(_amount.text, _currencyCode);
      final rate = _rateMicroNow;
      if (minor == null || rate == null) {
        showAppSnackBar(
          context,
          'Enter a valid amount or refresh exchange rates.',
          error: true,
        );
        return;
      }
      amountPaise = FinanceService.instance.convertToInrPaise(
        foreignMinorAmount: minor,
        rateMicro: rate,
      );
      if (amountPaise <= 0) {
        showAppSnackBar(context, 'Enter a valid amount.', error: true);
        return;
      }
      originalAmountMinor = minor;
      currencyRateMicro = rate;
    }
    if (!await _confirmDuplicateIfNeeded(entityId, amountPaise)) return;
    if (!await _confirmCreditLimitIfNeeded(entityId, amountPaise)) return;

    setState(() => _saving = true);
    final time = AppDate.isoTime(
      DateTime(2000, 1, 1, _time.hour, _time.minute),
    );
    final attachments = _attachments
        .map(
          (attachment) => TransactionAttachment(
            transactionId: widget.transactionId ?? 0,
            filePath: attachment.filePath,
            fileType: attachment.fileType,
            fileName: attachment.fileName,
            createdAt: attachment.createdAt,
          ),
        )
        .toList();

    try {
      final repo = ref.read(transactionRepositoryProvider);
      if (_isEditing) {
        await repo.update(
          id: widget.transactionId!,
          entityId: entityId,
          type: _type,
          amountPaise: amountPaise,
          paymentModeKey: _paymentModeKey,
          date: _date,
          time: time,
          description: _description.text,
          location: _location.text,
          isRecoverable: _expectReturn,
          isRepayable: _needToRepay,
          currencyCode: _currencyCode,
          originalAmountMinor: originalAmountMinor,
          currencyRateMicro: currencyRateMicro,
          dueDate: _isObligationPrincipal ? _dueDate : null,
          expectedReturnDate: _isObligationPrincipal
              ? _expectedReturnDate
              : null,
          categoryId: _categoryId,
          tagIds: _tagIds,
          attachments: attachments,
        );
      } else {
        await repo.create(
          entityId: entityId,
          type: _type,
          amountPaise: amountPaise,
          paymentModeKey: _paymentModeKey,
          date: _date,
          time: time,
          description: _description.text,
          location: _location.text,
          isRecoverable: _expectReturn,
          isRepayable: _needToRepay,
          currencyCode: _currencyCode,
          originalAmountMinor: originalAmountMinor,
          currencyRateMicro: currencyRateMicro,
          dueDate: _isObligationPrincipal ? _dueDate : null,
          expectedReturnDate: _isObligationPrincipal
              ? _expectedReturnDate
              : null,
          categoryId: _categoryId,
          tagIds: _tagIds,
          attachments: attachments,
        );
      }
      _saved = true;
      for (final removed in _removedAttachments) {
        await AttachmentService.instance.deleteFile(removed.filePath);
      }
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(
        context,
        _isEditing
            ? 'Transaction updated. Balances recalculated.'
            : 'Transaction saved. Balances recalculated.',
      );
      Navigator.of(context).pop(true);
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
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit transaction')),
        body: const Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit transaction' : 'New transaction'),
      ),
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              SegmentedButton<TransactionType>(
                segments: const [
                  ButtonSegment(
                    value: TransactionType.send,
                    label: Text('Send money'),
                    icon: Icon(Icons.north_east_rounded),
                  ),
                  ButtonSegment(
                    value: TransactionType.receive,
                    label: Text('Receive money'),
                    icon: Icon(Icons.south_west_rounded),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (selection) => setState(() {
                  _type = selection.first;
                  if (_type == TransactionType.receive) _expectReturn = true;
                  if (_type == TransactionType.send) _needToRepay = false;
                }),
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
              const SizedBox(height: 18),
              Text(
                'Currency',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AppColors.muted(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final code in FinanceService.supportedCurrencies)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(
                            '${Money.currencySymbols[code] ?? code} $code',
                          ),
                          selected: _currencyCode == code,
                          onSelected: (_) =>
                              setState(() => _currencyCode = code),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _AmountField(
                controller: _amount,
                type: _type,
                autofocus: widget.transactionId == null,
                currencySymbol:
                    Money.currencySymbols[_currencyCode] ?? _currencyCode,
                onOpenCalculator: _openCalculator,
              ),
              if (_currencyCode != 'INR') ...[
                const SizedBox(height: 6),
                Text(
                  _foreignPreview(),
                  style: TextStyle(
                    color: AppColors.muted(context),
                    fontSize: 12.5,
                  ),
                ),
              ],
              if (_type == TransactionType.send) ...[
                const SizedBox(height: 10),
                ObligationOptions(
                  firstLabel: 'Recoverable',
                  firstDescription: 'I expect to get this money back.',
                  secondLabel: 'Non-recoverable',
                  secondDescription: 'I do not expect to get this money back.',
                  firstSelected: _expectReturn,
                  onChanged: (first) => setState(() => _expectReturn = first),
                ),
                if (_expectReturn) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _PickerTile(
                          icon: Icons.event_outlined,
                          label: 'Due date (optional)',
                          value: _dueDate == null
                              ? 'Not set'
                              : AppDate.displayDate(_dueDate!),
                          onTap: () => _pickDueDate(isExpected: false),
                          onClear: _dueDate == null
                              ? null
                              : () => setState(() => _dueDate = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _PickerTile(
                          icon: Icons.event_available_outlined,
                          label: 'Expected return',
                          value: _expectedReturnDate == null
                              ? 'Not set'
                              : AppDate.displayDate(_expectedReturnDate!),
                          onTap: () => _pickDueDate(isExpected: true),
                          onClear: _expectedReturnDate == null
                              ? null
                              : () =>
                                    setState(() => _expectedReturnDate = null),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
              if (_type == TransactionType.receive) ...[
                const SizedBox(height: 10),
                ObligationOptions(
                  firstLabel: 'Non-repayable',
                  firstDescription: 'I do not need to return this money.',
                  secondLabel: 'Repayable',
                  secondDescription: 'I need to return this money.',
                  firstSelected: !_needToRepay,
                  onChanged: (first) => setState(() => _needToRepay = !first),
                ),
                if (_needToRepay) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: _PickerTile(
                          icon: Icons.event_outlined,
                          label: 'Due date (optional)',
                          value: _dueDate == null
                              ? 'Not set'
                              : AppDate.displayDate(_dueDate!),
                          onTap: () => _pickDueDate(isExpected: false),
                          onClear: _dueDate == null
                              ? null
                              : () => setState(() => _dueDate = null),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _PickerTile(
                          icon: Icons.event_available_outlined,
                          label: 'Expected repayment',
                          value: _expectedReturnDate == null
                              ? 'Not set'
                              : AppDate.displayDate(_expectedReturnDate!),
                          onTap: () => _pickDueDate(isExpected: true),
                          onClear: _expectedReturnDate == null
                              ? null
                              : () =>
                                    setState(() => _expectedReturnDate = null),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
              const SizedBox(height: 16),
              Text(
                'Entity *',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AppColors.muted(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              _EntitySelector(ledger: _selected, onTap: _pickEntity),
              if (_selected != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Remaining: to get '
                  '${Money.format(_selected!.recoverablePrincipalOutstandingPaise)}'
                  ' \u2022 to repay ${Money.format(_selected!.payableOutstandingPaise)}'
                  ' \u2022 net ${Money.format(_selected!.netBalancePaise, showSign: true)}',
                  style: TextStyle(
                    color: AppColors.muted(context),
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _PickerTile(
                      icon: Icons.category_outlined,
                      label: 'Category (optional)',
                      value: _categoryName ?? 'Uncategorized',
                      onTap: _pickCategory,
                      onClear: _categoryId == null
                          ? null
                          : () => setState(() {
                              _categoryId = null;
                              _categoryName = null;
                            }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PickerTile(
                      icon: Icons.sell_outlined,
                      label: 'Tags (optional)',
                      value: _tagNames.isEmpty
                          ? 'No tags'
                          : _tagNames.join(', '),
                      onTap: _pickTags,
                      onClear: _tagIds.isEmpty
                          ? null
                          : () => setState(() {
                              _tagIds.clear();
                              _tagNames.clear();
                            }),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                'Payment mode',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: AppColors.muted(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mode in PaymentMode.values)
                    ChoiceChip(
                      label: Text(mode.label),
                      avatar: Icon(
                        mode.icon,
                        size: 16,
                        color: _paymentModeKey == mode.name
                            ? Theme.of(context).colorScheme.primary
                            : AppColors.muted(context),
                      ),
                      selected: _paymentModeKey == mode.name,
                      onSelected: (_) =>
                          setState(() => _paymentModeKey = mode.name),
                    ),
                  for (final mode
                      in ref.watch(customPaymentModesProvider).value ??
                          const <CustomPaymentMode>[])
                    ChoiceChip(
                      label: Text(mode.displayName),
                      avatar: Icon(
                        Icons.payments_outlined,
                        size: 16,
                        color: _paymentModeKey == mode.displayName
                            ? Theme.of(context).colorScheme.primary
                            : AppColors.muted(context),
                      ),
                      selected: _paymentModeKey == mode.displayName,
                      onSelected: (_) =>
                          setState(() => _paymentModeKey = mode.displayName),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add mode'),
                    onPressed: () async {
                      final controller = TextEditingController();
                      final saved = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('New payment mode'),
                          content: TextField(
                            controller: controller,
                            autofocus: true,
                            maxLength: 30,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Mode name',
                              hintText: 'e.g. Wallet, Paytm',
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
                      if (name.isEmpty) return;
                      try {
                        final key = await ref
                            .read(paymentModeRepositoryProvider)
                            .resolveOrCreate(name);
                        ref.read(dataRevisionProvider.notifier).bump();
                        if (!mounted) return;
                        setState(() => _paymentModeKey = key);
                      } catch (e) {
                        if (!context.mounted) return;
                        showAppSnackBar(context, '$e', error: true);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: _PickerTile(
                      icon: Icons.calendar_month_outlined,
                      label: 'Date',
                      value: AppDate.displayDate(_date),
                      onTap: _pickDate,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PickerTile(
                      icon: Icons.schedule_rounded,
                      label: 'Time',
                      value: _time.format(context),
                      onTap: _pickTime,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _description,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 3,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'e.g. Rent for November',
                  alignLabelWithHint: true,
                  prefixIcon: Icon(Icons.notes_rounded, size: 20),
                ),
              ),
              TextFormField(
                controller: _location,
                textCapitalization: TextCapitalization.words,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Location (optional)',
                  hintText: 'e.g. Andheri, Mumbai',
                  prefixIcon: Icon(Icons.location_on_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    'Attachments',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppColors.muted(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${_attachments.length}',
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: AppColors.muted(context)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_attachments.isNotEmpty) ...[
                for (final attachment in _attachments)
                  _AttachmentTile(
                    attachment: attachment,
                    onRemove: () => _removeAttachment(attachment),
                  ),
                const SizedBox(height: 6),
              ],
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _takePhoto,
                    icon: const Icon(Icons.photo_camera_outlined, size: 18),
                    label: const Text('Take photo'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addAttachment(imageOnly: true),
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: const Text('Gallery'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _addAttachment(imageOnly: false),
                    icon: const Icon(Icons.attach_file_rounded, size: 18),
                    label: const Text('Document'),
                  ),
                ],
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
                label: Text(_isEditing ? 'Save changes' : 'Save transaction'),
              ),
              const SizedBox(height: 8),
              Text(
                'Saving recalculates the entity balance immediately. '
                'Attachments are stored privately on this device.',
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
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.controller,
    required this.type,
    this.currencySymbol = '\u20B9',
    this.onOpenCalculator,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final TransactionType type;
  final String currencySymbol;
  final VoidCallback? onOpenCalculator;

  /// New entries focus the amount immediately (fast small-transaction
  /// entry); edits keep the previous behavior.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final color = type.isSend
        ? AppColors.negative(context)
        : AppColors.positive(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            type == TransactionType.send ? 'AMOUNT SENT' : 'AMOUNT RECEIVED',
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                currencySymbol,
                style: TextStyle(
                  color: color,
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextFormField(
                  controller: controller,
                  autofocus: autofocus,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [AmountInputFormatter()],
                  validator: Validators.amount,
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    color: color,
                    letterSpacing: -0.5,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    hintText: '0.00',
                  ),
                ),
              ),
              if (onOpenCalculator != null)
                IconButton(
                  tooltip: 'Calculator',
                  onPressed: onOpenCalculator,
                  icon: const Icon(Icons.calculate_outlined, size: 22),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EntitySelector extends StatelessWidget {
  const _EntitySelector({required this.ledger, required this.onTap});

  final EntityLedger? ledger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          if (ledger == null)
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.muted(context).withValues(alpha: 0.10),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.person_search_rounded,
                color: AppColors.muted(context),
              ),
            )
          else
            EntityAvatar(
              name: ledger!.entity.displayName,
              type: ledger!.entity.type,
              size: 44,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  ledger?.entity.displayName ?? 'Select an entity',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  ledger == null
                      ? 'Search an existing person or business'
                      : '${ledger!.entity.type.label} · '
                            '${ledger!.status.shortLabel} '
                            '${Money.format(ledger!.outstandingPaise.abs())}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.muted(context)),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: AppColors.muted(context)),
        ],
      ),
    );
  }
}

class _PickerTile extends StatelessWidget {
  const _PickerTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: AppColors.muted(context)),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (onClear != null)
                      GestureDetector(
                        onTap: onClear,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(
                            Icons.close_rounded,
                            size: 16,
                            color: AppColors.muted(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({required this.attachment, required this.onRemove});

  final TransactionAttachment attachment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        radius: 14,
        child: Row(
          children: [
            Icon(
              attachment.isImage
                  ? Icons.image_outlined
                  : Icons.description_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                attachment.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            IconButton(
              tooltip: 'Remove attachment',
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntityPickerSheet extends ConsumerStatefulWidget {
  const _EntityPickerSheet({required this.selectedId, required this.onCreate});

  final int? selectedId;
  final Future<EntityLedger?> Function() onCreate;

  @override
  ConsumerState<_EntityPickerSheet> createState() => _EntityPickerSheetState();
}

class _EntityPickerSheetState extends ConsumerState<_EntityPickerSheet> {
  final TextEditingController _search = TextEditingController();
  bool _creating = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final ledger = await widget.onCreate();
      if (ledger != null && mounted) {
        Navigator.of(context).pop(ledger);
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledgers = ref.watch(allEntityLedgersProvider);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.82,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Row(
              children: [
                Text(
                  'Choose entity',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
                FilledButton.tonalIcon(
                  onPressed: _creating ? null : _create,
                  icon: _creating
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.person_add_alt_1_rounded, size: 18),
                  label: const Text('New'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              controller: _search,
              autofocus: false,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search by name or phone',
                prefixIcon: Icon(Icons.search_rounded, size: 21),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: AsyncView<List<EntityLedger>>(
              value: ledgers,
              onRetry: () => ref.invalidate(allEntityLedgersProvider),
              data: (all) {
                final query = _search.text.trim().toLowerCase();
                final filtered = all.where((ledger) {
                  if (ledger.entity.isArchived) return false;
                  if (query.isEmpty) return true;
                  final name = ledger.entity.displayName.toLowerCase();
                  final phone = (ledger.entity.phone ?? '').toLowerCase();
                  return name.contains(query) || phone.contains(query);
                }).toList();
                if (filtered.isEmpty) {
                  return EmptyState(
                    compact: true,
                    icon: Icons.person_search_rounded,
                    title: 'No entities found',
                    message: query.isEmpty
                        ? 'Create your first person or business to record money.'
                        : 'No active entity matches "$query".',
                    actionLabel: 'Create entity',
                    onAction: _create,
                  );
                }
                return ListView(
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
                          child: EntitySelectableTile(
                            ledger: ledger,
                            onTap: () => Navigator.of(context).pop(ledger),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimal entity row used by the picker; avoids importing dashboard code.
class EntitySelectableTile extends StatelessWidget {
  const EntitySelectableTile({
    super.key,
    required this.ledger,
    required this.onTap,
  });

  final EntityLedger ledger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            EntityAvatar(
              name: ledger.entity.displayName,
              type: ledger.entity.type,
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ledger.entity.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${ledger.entity.type.label} · '
                    '${ledger.status.shortLabel} '
                    '${Money.format(ledger.outstandingPaise.abs())}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.muted(context)),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, size: 20),
          ],
        ),
      ),
    );
  }
}
