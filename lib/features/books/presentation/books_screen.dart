import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/firebase_bootstrap.dart';
import '../../../shared/models/book.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../sync/data/shared_book_service.dart';
import '../../sync/data/sync_backend.dart';
import '../../sync/data/sync_crypto.dart';

/// Lists ledger books and switches between them. Each book is a fully
/// separate on-device database; switching never merges or moves data.
///
/// Personal books never leave this phone. Virtual books are created once and
/// managed by every person who joins with the owner's NAMU key.
class BooksScreen extends ConsumerWidget {
  const BooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(booksProvider);
    final active = ref.watch(activeBookProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My books'),
        actions: [
          IconButton(
            tooltip: 'New personal book',
            onPressed: () => _create(context, ref),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New personal book'),
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<LedgerBook>>(
          value: books,
          onRetry: () => ref.invalidate(booksProvider),
          data: (items) {
            final personal = items
                .where((b) => b.kind == BookKind.personal)
                .toList(growable: false);
            final virtual = items
                .where((b) => b.kind == BookKind.virtual)
                .toList(growable: false);
            return ListView(
              padding: pagePadding(context),
              children: [
                Text(
                  'Personal books stay only on this phone. Virtual books are '
                  'shared with one NAMU key and sync across every phone that '
                  'joins. Backups cover the currently open book.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                _VirtualBookCard(
                  key: ValueKey(active?.id ?? -1),
                  activeBook: active,
                ),
                const SizedBox(height: 6),
                _section(
                  context,
                  ref,
                  title: 'Personal books',
                  subtitle: 'Private to this device',
                  items: personal,
                  active: active,
                  emptyText: 'No personal books yet.',
                ),
                _section(
                  context,
                  ref,
                  title: 'Virtual books',
                  subtitle: 'Shared and synced',
                  items: virtual,
                  active: active,
                  emptyText: 'No virtual books yet. Create one above.',
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String subtitle,
    required List<LedgerBook> items,
    required LedgerBook? active,
    required String emptyText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(
          title: title,
          subtitle: subtitle,
          padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
        ),
        if (items.isEmpty)
          AppCard(
            child: Text(
              emptyText,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  _bookTile(context, ref, items[i], active),
                  if (i < items.length - 1) const Divider(height: 1),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _bookTile(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
    LedgerBook? active,
  ) {
    final isActive = active?.id == book.id;
    final subtitle = <String>[
      if (book.isDefault)
        'Default book'
      else
        'Created ${book.createdAt.day}-${book.createdAt.month}-${book.createdAt.year}',
      if (book.isVirtual)
        book.isShared ? 'Virtual • synced' : 'Virtual • not connected'
      else
        'Personal • on this phone',
    ].join(' • ');
    return ListTile(
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isActive
                ? Icons.radio_button_checked_rounded
                : Icons.radio_button_unchecked_rounded,
          ),
          const SizedBox(width: 8),
          Icon(
            book.isVirtual ? Icons.cloud_outlined : Icons.book_outlined,
            size: 18,
          ),
        ],
      ),
      title: Text(book.displayName),
      subtitle: Text(subtitle),
      trailing: PopupMenuButton<String>(
        tooltip: 'Book actions',
        onSelected: (value) {
          if (value == 'rename') {
            _rename(context, ref, book);
          } else if (value == 'delete') {
            _delete(context, ref, book);
          } else if (value == 'copyKey') {
            _copyKeyForBook(context, ref, book);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(value: 'rename', child: Text('Rename')),
          if (book.isShared)
            const PopupMenuItem(value: 'copyKey', child: Text('Copy NAMU key')),
          if (!book.isDefault)
            const PopupMenuItem(value: 'delete', child: Text('Delete forever')),
        ],
      ),
      onTap: () => _switch(context, ref, book),
    );
  }

  Future<void> _copyKeyForBook(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final key = await ref.read(sharedBookServiceProvider).keyForBook(book);
    if (key == null) {
      if (context.mounted) {
        showAppSnackBar(
          context,
          'No NAMU key is stored on this phone for "${book.displayName}". '
          'Ask the owner to resend it.',
          error: true,
        );
      }
      return;
    }
    await Clipboard.setData(ClipboardData(text: key));
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      'NAMU key copied — send it to your collaborators.',
    );
  }

  Future<void> _switch(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final active = ref.read(activeBookProvider).value;
    if (active?.id == book.id) return;
    await ref.read(booksRepositoryProvider).switchTo(book);
    ref.read(dataRevisionProvider.notifier).bump();
    ref.invalidate(booksProvider);
    ref.invalidate(activeBookProvider);
    await ref.read(appSettingsProvider.notifier).reload();
    if (context.mounted) {
      showAppSnackBar(context, 'Opened "${book.displayName}".');
      Navigator.of(context).pop();
    }
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = await _askName(
      context,
      title: 'New personal book',
      hint: 'e.g. Business',
    );
    if (name == null || !context.mounted) return;
    try {
      final book = await ref.read(booksRepositoryProvider).create(name);
      ref.invalidate(booksProvider);
      if (!context.mounted) return;
      await _switch(context, ref, book);
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not create book: $error', error: true);
      }
    }
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final name = await _askName(
      context,
      title: 'Rename book',
      hint: book.displayName,
      initial: book.displayName,
    );
    if (name == null || !context.mounted) return;
    await ref.read(booksRepositoryProvider).rename(book.id, name);
    ref.invalidate(booksProvider);
    ref.invalidate(activeBookProvider);
    ref.read(dataRevisionProvider.notifier).bump();
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    LedgerBook book,
  ) async {
    final remoteNote = book.isVirtual
        ? ' Other phones keep their copies; delete the shared book in '
              'Firestore to erase the server copy too.'
        : '';
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${book.displayName}" forever?',
      message:
          'This permanently deletes this book and every entry in it on this '
          'phone.$remoteNote Other books are not affected. This cannot be undone.',
      confirmLabel: 'Delete forever',
      destructive: true,
      icon: Icons.delete_forever_outlined,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ref.read(booksRepositoryProvider).deleteBook(book.id);
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      await ref.read(appSettingsProvider.notifier).reload();
      if (context.mounted) {
        showAppSnackBar(context, 'Book deleted.');
      }
    } catch (error) {
      if (context.mounted) {
        showAppSnackBar(context, 'Could not delete book: $error', error: true);
      }
    }
  }

  Future<String?> _askName(
    BuildContext context, {
    required String title,
    required String hint,
    String initial = '',
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(labelText: 'Book name', hintText: hint),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.isEmpty) return null;
    return result;
  }
}

/// Card for the currently open book. Personal books explain that they are
/// private; virtual books show their one shareable NAMU key, sync status, and
/// sync/leave controls.
class _VirtualBookCard extends ConsumerStatefulWidget {
  const _VirtualBookCard({super.key, required this.activeBook});

  final LedgerBook? activeBook;

  @override
  ConsumerState<_VirtualBookCard> createState() => _VirtualBookCardState();
}

class _VirtualBookCardState extends ConsumerState<_VirtualBookCard> {
  SharedBookState? _shared;
  String? _key;
  String? _memberName;
  bool _loaded = false;
  final bool _busy = false;
  final bool _configured = FirebaseBootstrap.hasBeenConfigured;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh(autoSync: widget.activeBook?.isVirtual == true);
    });
  }

  Future<void> _refresh({bool autoSync = false}) async {
    final service = ref.read(sharedBookServiceProvider);
    if (autoSync) {
      final result = await service.trySyncQuietly();
      if (result != null &&
          (result.pulled > 0 || result.pushed > 0) &&
          mounted) {
        ref.read(dataRevisionProvider.notifier).bump();
      }
    }
    final state = await service.state();
    final key = await service.currentBookKey();
    final memberName = await ref
        .read(settingsRepositoryProvider)
        .get(AppConstants.settingVirtualMemberName);
    if (!mounted) return;
    setState(() {
      _shared = state;
      _key = key;
      _memberName = memberName;
      _loaded = true;
    });
  }

  Future<T?> _runBusy<T>(
    Future<T> action, {
    String message = 'Working…',
  }) async {
    if (!mounted) return null;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(strokeWidth: 2),
            const SizedBox(width: 14),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
    try {
      return await action;
    } finally {
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  void _handleError(Object error) {
    if (!mounted) return;
    if (error is SyncNotConfiguredException) {
      _showSetup();
      return;
    }
    showAppSnackBar(context, _errorText(error), error: true);
  }

  String _errorText(Object error) {
    if (error is SyncCryptoException) return error.message;
    if (error is SyncNotConfiguredException) return error.message;
    if (error is ArgumentError) return '${error.message}';
    if (error is StateError) return error.message;
    if (error.toString().contains('permission-denied')) {
      return 'Firebase rejected this request before sign-in was ready. '
          'Please try again; if it repeats, reinstall the latest APK.';
    }
    return error.toString();
  }

  String _formatDateTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  /// Every member of a virtual book enters the name other phones will see
  /// next to entries they add. Cancelling aborts the create/join, so a book
  /// is never added half-way without its local member name.
  Future<String?> _askMemberName() async {
    final name = await showAppTextFieldDialog(
      context: context,
      title: 'Your name in this book',
      hint: 'e.g. Asha',
      label: 'Your name',
      maxLength: 40,
    );
    if (name == null || name.trim().isEmpty) return null;
    return name.trim();
  }

  /// Lets a member set/change their name after joining (e.g. books joined
  /// before the name prompt existed). Only future entries get the new name;
  /// earlier entries keep whoever created them.
  Future<void> _setMemberName() async {
    final name = await _askMemberName();
    if (name == null || !mounted) return;
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingVirtualMemberName, name);
    if (!mounted) return;
    await _refresh();
    if (!mounted) return;
    showAppSnackBar(
      context,
      'You will appear as "$name" on entries you add in this book.',
    );
  }

  Future<void> _createVirtual() async {
    final name = await showAppTextFieldDialog(
      context: context,
      title: 'New virtual book',
      hint: 'e.g. Family expenses',
      label: 'Book name',
      maxLength: 40,
    );
    if (name == null || !mounted) return;
    final memberName = await _askMemberName();
    if (memberName == null || !mounted) return;
    try {
      final result = await _runBusy(
        ref
            .read(sharedBookServiceProvider)
            .createVirtualBook(name: name, memberName: memberName),
        message: 'Creating virtual book…',
      );
      if (result == null || !mounted) return;
      // Show the key before invalidating book providers: the card is keyed by
      // active book id and will be rebuilt once the new book becomes active.
      await _showKeyDialog(result.key, created: true);
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      await ref.read(appSettingsProvider.notifier).reload();
      await _refresh();
    } catch (error) {
      _handleError(error);
    }
  }

  /// Re-reads the book registry and the active book after a join/create,
  /// waiting until the lists actually hold the new values. Joining switches
  /// the live database to the new book, so every cached provider must be
  /// refreshed here — otherwise the book only shows up after an app restart.
  Future<void> _refreshBookLists() async {
    ref.invalidate(booksProvider);
    ref.invalidate(activeBookProvider);
    ref.read(dataRevisionProvider.notifier).bump();
    try {
      await ref.read(booksProvider.future);
      await ref.read(activeBookProvider.future);
    } catch (_) {
      // The lists surface their own errors; never mask the join result.
    }
    await ref.read(appSettingsProvider.notifier).reload();
  }

  Future<void> _joinVirtual() async {
    final key = await showAppTextFieldDialog(
      context: context,
      title: 'Join a virtual book',
      hint: 'NAMU1-XXXXXXXXXXXX-…',
      label: 'NAMU book key',
      maxLength: 300,
    );
    if (key == null || !mounted) return;
    final memberName = await _askMemberName();
    if (memberName == null || !mounted) return;
    try {
      final book = await _runBusy(
        ref
            .read(sharedBookServiceProvider)
            .joinVirtualBook(key: key, memberName: memberName),
        message: 'Joining virtual book…',
      );
      if (book == null) return;
      // Stay on My books so the joined book is visible right away in the
      // Virtual books list and as the active book above.
      await _refreshBookLists();
      if (!mounted) return;
      var received = 0;
      try {
        received = await ref.read(transactionRepositoryProvider).count();
      } catch (_) {
        // The count is decorative; the join itself already succeeded.
      }
      if (!mounted) return;
      showAppSnackBar(
        context,
        received > 0
            ? 'Joined "${book.displayName}" — '
                  '$received transaction(s) received.'
            : 'Joined "${book.displayName}".',
      );
      await _refresh();
    } catch (error) {
      // Joining creates and activates the book before the first sync runs,
      // so even a sync failure must refresh the lists immediately.
      await _refreshBookLists();
      if (!mounted) return;
      _handleError(error);
    }
  }

  Future<void> _syncNow() async {
    try {
      final result = await _runBusy(
        ref.read(sharedBookServiceProvider).syncNow(),
        message: 'Syncing…',
      );
      if (result == null) return;
      if ((result.pulled > 0 || result.pushed > 0) && mounted) {
        ref.read(dataRevisionProvider.notifier).bump();
      }
      await _refresh();
      if (!mounted) return;
      showAppSnackBar(
        context,
        'Synced: ${result.pulled} received, ${result.pushed} sent.',
      );
    } catch (error) {
      _handleError(error);
    }
  }

  Future<void> _stopSharing() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Leave this virtual book?',
      message:
          'This phone stops syncing and the book becomes personal here. '
          'Your local entries stay exactly as they are, and the other phones '
          'keep their copies.',
      confirmLabel: 'Leave book',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await _runBusy(
        ref.read(sharedBookServiceProvider).stopSharingCurrentBook(),
        message: 'Leaving book…',
      );
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      await _refresh();
      if (!mounted) return;
      showAppSnackBar(context, 'Left the virtual book on this phone.');
    } catch (error) {
      _handleError(error);
    }
  }

  Future<void> _copyKey(String key) async {
    await Clipboard.setData(ClipboardData(text: key));
    if (!mounted) return;
    showAppSnackBar(context, 'NAMU key copied.');
  }

  Future<void> _shareKey(String key) async {
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Join my NAMU virtual book.\n'
            'Open NAMU > Settings > My books > Join a virtual book and paste '
            'this key:\n$key\n\n'
            'Anyone with this key can add, edit and delete entries in the '
            'book, so share it only with people you trust.',
        subject: 'NAMU virtual book key',
      ),
    );
  }

  Future<void> _showKeyDialog(String key, {required bool created}) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(created ? 'Your virtual book is ready' : 'NAMU book key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              created
                  ? 'Send this one key to everyone who should manage the '
                        'book. They paste it in My books > Join a virtual book.'
                  : 'Send this key only to people you trust — it gives full '
                        'access to the book.',
            ),
            const SizedBox(height: 12),
            SelectableText(
              key,
              style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await _copyKey(key);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _shareKey(key);
            },
            child: const Text('Share'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  void _showSetup() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Set up live sharing'),
        content: const SingleChildScrollView(
          child: SelectableText(
            'Live sharing uses your own free Firebase project — NAMU has no '
            'server of its own, and nothing leaves this phone until a '
            'virtual book is created.\n\n'
            '1. Create a Firebase project and add an Android app with package '
            'name com.namuapp.namu.\n'
            '2. In this project folder run:\n'
            '   dart pub global activate flutterfire_cli\n'
            '   flutterfire configure\n'
            '3. Create a Firestore database and publish firestore.rules from '
            'the repo root.\n'
            '4. In Authentication, enable Anonymous sign-in.\n'
            '5. Rebuild NAMU and reopen My books.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = widget.activeBook;
    final shared = _shared;
    final isShared = shared?.enabled == true;
    final key = _key;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_sync_outlined),
              const SizedBox(width: 10),
              Text(
                'Virtual book',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (active == null)
            Text(
              'Open a book to see its sharing options.',
              style: theme.textTheme.bodySmall,
            )
          else if (!_loaded)
            const Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text('Checking book status…'),
              ],
            )
          else if (active.isPersonal)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '"${active.displayName}" is personal — it never leaves '
                  'this phone. Create a virtual book to let several people '
                  'manage one ledger, or join someone else\'s with their key.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _createVirtual,
                      icon: const Icon(Icons.cloud_outlined),
                      label: const Text('Create virtual book'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _joinVirtual,
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('Join with key'),
                    ),
                  ],
                ),
                if (!_configured) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _showSetup,
                    child: const Text('How live sharing works'),
                  ),
                ],
              ],
            )
          else if (!isShared || key == null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This virtual book is not connected on this phone. Join '
                  'again with the owner\'s key to sync it.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _createVirtual,
                      icon: const Icon(Icons.cloud_outlined),
                      label: const Text('Create virtual book'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _joinVirtual,
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('Join with key'),
                    ),
                  ],
                ),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_outline_rounded),
                  title: const Text('Your name in this book'),
                  subtitle: Text(
                    _memberName?.trim().isNotEmpty == true
                        ? _memberName!.trim()
                        : 'Not set — tap to add your name',
                  ),
                  trailing: const Icon(Icons.edit_outlined, size: 18),
                  onTap: _busy ? null : _setMemberName,
                ),
                const SizedBox(height: 4),
                Text('NAMU key', style: theme.textTheme.labelMedium),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        key,
                        maxLines: 2,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy NAMU key',
                      onPressed: _busy ? null : () => _copyKey(key),
                      icon: const Icon(Icons.copy_outlined),
                    ),
                    IconButton(
                      tooltip: 'Share NAMU key',
                      onPressed: _busy ? null : () => _shareKey(key),
                      icon: const Icon(Icons.share_outlined),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Everyone with this key can manage this book. '
                  'Wallet ID: ${shared?.formattedWalletId ?? '—'}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  shared?.lastSyncedAt == null
                      ? 'Not synced yet on this phone.'
                      : 'Last synced: ${_formatDateTime(shared!.lastSyncedAt!)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _syncNow,
                      icon: const Icon(Icons.sync_outlined),
                      label: const Text('Sync now'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _showKeyDialog(key, created: false),
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('Show key'),
                    ),
                    // More than one virtual book per phone: creating/joining
                    // another never replaces the books already listed below.
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _createVirtual,
                      icon: const Icon(Icons.cloud_outlined),
                      label: const Text('Create virtual book'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _joinVirtual,
                      icon: const Icon(Icons.key_outlined),
                      label: const Text('Join with key'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _stopSharing,
                      child: const Text('Leave book'),
                    ),
                  ],
                ),
              ],
            ),
          if (_busy) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }
}

/// Small reusable prompt for a book name or a pasted NAMU key.
Future<String?> showAppTextFieldDialog({
  required BuildContext context,
  required String title,
  required String hint,
  required String label,
  required int maxLength,
}) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: maxLength,
        maxLines: maxLength > 100 ? 3 : 1,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (result == null || result.isEmpty) return null;
  return result;
}
