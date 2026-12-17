import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/services/firebase_bootstrap.dart';
import '../../../core/utils/sync_ids.dart';
import '../../../shared/models/book.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../sync/data/shared_book_service.dart';
import '../../sync/data/sync_backend.dart';
import '../../sync/data/sync_crypto.dart';

/// Lists ledger books and switches between them. Each book is a fully
/// separate on-device database; switching never merges or moves data.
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
            tooltip: 'New book',
            onPressed: () => _create(context, ref),
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New book'),
      ),
      body: SafeArea(
        bottom: false,
        child: AsyncView<List<LedgerBook>>(
          value: books,
          onRetry: () => ref.invalidate(booksProvider),
          data: (items) => ListView(
            padding: pagePadding(context),
            children: [
              Text(
                'Each book is a separate ledger on this device. Backups '
                'always cover the currently open book.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              const _SharedBookCard(),
              const SizedBox(height: 14),
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      ListTile(
                        leading: Icon(
                          active?.id == items[i].id
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_unchecked_rounded,
                        ),
                        title: Text(items[i].displayName),
                        subtitle: Text(
                          [
                            items[i].isDefault
                                ? 'Default book'
                                : 'Created ${items[i].createdAt.day}-${items[i].createdAt.month}-${items[i].createdAt.year}',
                            if (items[i].isShared) 'Shared book',
                          ].join(' • '),
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Book actions',
                          onSelected: (value) {
                            if (value == 'rename') {
                              _rename(context, ref, items[i]);
                            } else if (value == 'delete') {
                              _delete(context, ref, items[i]);
                            } else if (value == 'copyWallet') {
                              final wallet = SyncIds.formatWalletId(
                                items[i].walletId,
                              );
                              Clipboard.setData(ClipboardData(text: wallet));
                              showAppSnackBar(
                                context,
                                'Wallet ID copied: $wallet',
                              );
                            }
                          },
                          itemBuilder: (context) => [
                            const PopupMenuItem(
                              value: 'rename',
                              child: Text('Rename'),
                            ),
                            if (items[i].isShared)
                              const PopupMenuItem(
                                value: 'copyWallet',
                                child: Text('Copy Wallet ID'),
                              ),
                            if (!items[i].isDefault)
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete forever'),
                              ),
                          ],
                        ),
                        onTap: () => _switch(context, ref, items[i]),
                      ),
                      if (i < items.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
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
      title: 'New book',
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
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete "${book.displayName}" forever?',
      message:
          'This permanently deletes this book and every entry in it. '
          'Other books are not affected. This cannot be undone.',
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

/// Live-sharing card for the currently open book: share it with a Wallet ID
/// + password, join someone else's shared book, sync now, or stop sharing.
class _SharedBookCard extends ConsumerStatefulWidget {
  const _SharedBookCard();

  @override
  ConsumerState<_SharedBookCard> createState() => _SharedBookCardState();
}

class _SharedBookCardState extends ConsumerState<_SharedBookCard> {
  SharedBookState? _shared;
  bool _loaded = false;
  bool _busy = false;
  bool _configured = false;

  @override
  void initState() {
    super.initState();
    _configured = FirebaseBootstrap.hasBeenConfigured;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refresh(autoSync: true);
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
    if (!mounted) return;
    setState(() {
      _shared = state;
      _loaded = true;
    });
  }

  void _setBusy(bool value) {
    if (!mounted) return;
    setState(() => _busy = value);
  }

  String _errorText(Object error) {
    if (error is SyncCryptoException) return error.message;
    if (error is SyncNotConfiguredException) return error.message;
    if (error is ArgumentError) return '${error.message}';
    if (error is StateError) return error.message;
    return error.toString();
  }

  void _handleError(Object error) {
    if (!mounted) return;
    if (error is SyncNotConfiguredException) {
      _showSetup();
      return;
    }
    showAppSnackBar(context, _errorText(error), error: true);
  }

  String _formatDateTime(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}-${two(d.month)}-${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _copyWallet(String formatted) async {
    await Clipboard.setData(ClipboardData(text: formatted));
    if (!mounted) return;
    showAppSnackBar(context, 'Wallet ID copied: $formatted');
  }

  Future<void> _shareWallet(String formatted) async {
    await SharePlus.instance.share(
      ShareParams(
        text:
            'Join my NAMU shared book.\n'
            'Wallet ID: $formatted\n'
            'In NAMU open Settings > My books > Join a shared book, enter '
            'this Wallet ID and the book password (I will send the password '
            'separately).',
        subject: 'NAMU Wallet ID',
      ),
    );
  }

  Future<void> _shareBook() async {
    final password = await _askBookPassword();
    if (password == null || !mounted) return;
    _setBusy(true);
    try {
      final formatted = await ref
          .read(sharedBookServiceProvider)
          .shareCurrentBook(password: password);
      await _refresh();
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      if (!mounted) return;
      _setBusy(false);
      await _showWalletDialog(formatted);
    } catch (error) {
      _setBusy(false);
      _handleError(error);
    }
  }

  Future<String?> _askBookPassword() async {
    final passwordController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorText;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Share this book'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Set a password for this shared book. Anyone joining needs '
                'this Wallet ID and the password. The data itself is '
                'encrypted with this password.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: passwordController,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Book password',
                  hintText: 'At least 4 characters',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: confirmController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm password',
                ),
              ),
              if (errorText != null) ...[
                const SizedBox(height: 8),
                Text(
                  errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final password = passwordController.text;
                if (password.length < 4) {
                  setDialogState(
                    () => errorText =
                        'Use at least 4 characters so it is hard to guess.',
                  );
                  return;
                }
                if (password != confirmController.text) {
                  setDialogState(() => errorText = 'Passwords do not match.');
                  return;
                }
                Navigator.pop(context, password);
              },
              child: const Text('Share book'),
            ),
          ],
        ),
      ),
    );
    passwordController.dispose();
    confirmController.dispose();
    return result;
  }

  Future<void> _showWalletDialog(String formatted) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your Wallet ID'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              formatted,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Send this Wallet ID to your friend. Send the book password '
              'in a separate message, so one leaked message cannot open '
              'the book. On their phone: Settings > My books > Join a '
              'shared book.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await _copyWallet(formatted);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              await _shareWallet(formatted);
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

  Future<void> _joinBook() async {
    final walletController = TextEditingController();
    final passwordController = TextEditingController();
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Join a shared book'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter the Wallet ID and book password the owner shared '
              'with you. A new book with their data will appear on this '
              'phone and stay in sync.',
            ),
            const SizedBox(height: 14),
            TextField(
              controller: walletController,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Wallet ID',
                hintText: 'XXXX-XXXX-XXXX',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Book password'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, (
              walletController.text.trim(),
              passwordController.text,
            )),
            child: const Text('Join book'),
          ),
        ],
      ),
    );
    walletController.dispose();
    passwordController.dispose();
    if (result == null || !mounted) return;

    _setBusy(true);
    try {
      final book = await ref
          .read(sharedBookServiceProvider)
          .joinBook(walletIdInput: result.$1, password: result.$2);
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      ref.read(dataRevisionProvider.notifier).bump();
      await ref.read(appSettingsProvider.notifier).reload();
      if (!mounted) return;
      _setBusy(false);
      showAppSnackBar(context, 'Joined shared book "${book.displayName}".');
      Navigator.of(context).pop();
    } catch (error) {
      _setBusy(false);
      _handleError(error);
    }
  }

  Future<void> _syncNow() async {
    _setBusy(true);
    try {
      final result = await ref.read(sharedBookServiceProvider).syncNow();
      if (result.pulled > 0 && mounted) {
        ref.read(dataRevisionProvider.notifier).bump();
      }
      await _refresh();
      if (!mounted) return;
      _setBusy(false);
      showAppSnackBar(
        context,
        'Synced: ${result.pulled} received, ${result.pushed} sent.',
      );
    } catch (error) {
      _setBusy(false);
      _handleError(error);
    }
  }

  Future<void> _stopSharing() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Stop sharing this book?',
      message:
          'This phone will stop syncing the book. Your local copy stays '
          'exactly as it is, and other phones keep their copies. The '
          'server copy remains in Firestore until the owner deletes it '
          'there.',
      confirmLabel: 'Stop sharing',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    _setBusy(true);
    try {
      await ref.read(sharedBookServiceProvider).stopSharingCurrentBook();
      ref.invalidate(booksProvider);
      ref.invalidate(activeBookProvider);
      await _refresh();
      if (!mounted) return;
      _setBusy(false);
      showAppSnackBar(context, 'Stopped sharing on this phone.');
    } catch (error) {
      _setBusy(false);
      _handleError(error);
    }
  }

  void _showSetup() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Set up live sharing'),
        content: const SingleChildScrollView(
          child: SelectableText(
            'Live sharing uses your own free Firebase project — NAMU has '
            'no server of its own, and until setup nothing leaves this '
            'phone.\n\n'
            '1. Go to console.firebase.google.com and create a project.\n'
            '2. Add an Android app with package name com.namuapp.namu.\n'
            '3. In this project folder run:\n'
            '   dart pub global activate flutterfire_cli\n'
            '   flutterfire configure\n'
            '   (this writes lib/firebase_options.dart — never commit '
            'real keys you do not want public.)\n'
            '4. Firebase console > Firestore Database > Create database, '
            'then paste the rules from firestore.rules (repo root) into '
            'the Rules tab and publish.\n'
            '5. Authentication > Sign-in method > enable Anonymous.\n'
            '6. Rebuild NAMU and reopen My books.\n\n'
            'After that, sharing needs no accounts: a Wallet ID plus the '
            'book password you choose is all your friend enters.',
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
    final shared = _shared;
    final isShared = shared?.enabled == true;
    final formatted = shared?.formattedWalletId;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_sync_outlined),
              const SizedBox(width: 10),
              Text(
                'Live shared book',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (!_loaded)
            const Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Text('Checking sharing status…'),
              ],
            )
          else if (!_configured && !isShared)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Live sync is not set up in this build yet. NAMU works '
                  'fully offline until you connect your own Firebase '
                  'project (free tier is enough).',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _showSetup,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('How to set it up'),
                ),
              ],
            )
          else if (!isShared)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Share this book with a Wallet ID and password. Your '
                  'friend enters them on their phone and can view, add, '
                  'edit and delete transactions — changes sync between '
                  'phones. Payloads are encrypted with the book '
                  'password.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _shareBook,
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Share this book'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _joinBook,
                      icon: const Icon(Icons.group_add_outlined),
                      label: const Text('Join a shared book'),
                    ),
                  ],
                ),
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Wallet ID', style: theme.textTheme.labelMedium),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        formatted ?? '',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy Wallet ID',
                      onPressed: _busy || formatted == null
                          ? null
                          : () => _copyWallet(formatted),
                      icon: const Icon(Icons.copy_outlined),
                    ),
                    IconButton(
                      tooltip: 'Share Wallet ID',
                      onPressed: _busy || formatted == null
                          ? null
                          : () => _shareWallet(formatted),
                      icon: const Icon(Icons.share_outlined),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  shared!.lastSyncedAt == null
                      ? 'Not synced yet on this phone.'
                      : 'Last synced: ${_formatDateTime(shared.lastSyncedAt!)}',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: _busy ? null : _syncNow,
                      icon: _busy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_outlined),
                      label: const Text('Sync now'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _stopSharing,
                      child: const Text('Stop sharing'),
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
