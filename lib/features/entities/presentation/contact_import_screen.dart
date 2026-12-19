import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/contact_picker_service.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

class ContactImportScreen extends ConsumerStatefulWidget {
  const ContactImportScreen({super.key});

  @override
  ConsumerState<ContactImportScreen> createState() =>
      _ContactImportScreenState();
}

class _ContactImportScreenState extends ConsumerState<ContactImportScreen> {
  final TextEditingController _search = TextEditingController();
  final Set<int> _selected = <int>{};
  ContactPickResult _result = const ContactPickResult(
    granted: false,
    contacts: [],
  );
  EntityType _type = EntityType.person;
  bool _loading = true;
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    setState(() => _loading = true);
    final result = await ref.read(contactPickerServiceProvider).readContacts();
    if (!mounted) return;
    setState(() {
      _result = result;
      _selected.clear();
      _loading = false;
    });
  }

  List<DeviceContact> get _visibleContacts {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _result.contacts;
    return _result.contacts.where((contact) {
      return contact.displayName.toLowerCase().contains(query) ||
          (contact.phone ?? '').contains(query) ||
          (contact.email ?? '').toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _import() async {
    if (_selected.isEmpty || _importing) return;
    setState(() => _importing = true);
    try {
      final contacts = _selected.map((i) => _result.contacts[i]).toList();
      final outcome = await ref
          .read(contactImportRepositoryProvider)
          .import(contacts, type: _type);
      ref.read(dataRevisionProvider.notifier).bump();
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Imported ${outcome.created}, skipped ${outcome.skipped}.',
      );
      Navigator.of(context).pop(outcome);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          'Could not import contacts: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import contacts'),
        actions: [
          if (!_loading)
            IconButton(
              tooltip: 'Reload contacts',
              onPressed: _loadContacts,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : !_result.granted || _result.contacts.isEmpty
            ? _EmptyState(result: _result, onRetry: _loadContacts)
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: SegmentedButton<EntityType>(
                      selected: {_type},
                      onSelectionChanged: (values) {
                        if (values.isEmpty) return;
                        setState(() => _type = values.first);
                      },
                      segments: const [
                        ButtonSegment(
                          value: EntityType.person,
                          label: Text('People'),
                          icon: Icon(Icons.person_outline_rounded),
                        ),
                        ButtonSegment(
                          value: EntityType.business,
                          label: Text('Businesses'),
                          icon: Icon(Icons.business_outlined),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Search contacts',
                        prefixIcon: const Icon(Icons.search_rounded, size: 21),
                      ),
                    ),
                  ),
                  if (_result.message != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        _result.message!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _visibleContacts.length,
                      itemBuilder: (context, index) {
                        final contact = _visibleContacts[index];
                        final sourceIndex = _result.contacts.indexOf(contact);
                        final subtitle = [contact.phone, contact.email]
                            .where((value) => value != null && value.isNotEmpty)
                            .join(' • ');
                        return CheckboxListTile(
                          value: _selected.contains(sourceIndex),
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              _selected.add(sourceIndex);
                            } else {
                              _selected.remove(sourceIndex);
                            }
                          }),
                          title: Text(contact.displayName),
                          subtitle: subtitle.isEmpty ? null : Text(subtitle),
                        );
                      },
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: FilledButton.icon(
                        onPressed: _selected.isEmpty || _importing
                            ? null
                            : _import,
                        icon: _importing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_rounded),
                        label: Text(
                          _selected.isEmpty
                              ? 'Select contacts to import'
                              : 'Import ${_selected.length} contact'
                                    '${_selected.length == 1 ? '' : 's'}',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.result, required this.onRetry});

  final ContactPickResult result;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.contacts_outlined,
              size: 54,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 14),
            Text(
              result.message ??
                  'No contacts were found. NAMU only reads contacts you choose '
                      'to import; nothing is uploaded.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
