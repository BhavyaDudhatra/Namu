import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/book_key.dart';
import '../../../core/utils/sync_ids.dart';
import '../../../shared/models/book.dart';
import '../../books/data/books_repository.dart';
import '../../entities/data/entity_repository.dart';
import '../../settings/data/settings_repository.dart';
import '../../transactions/data/organization_repository.dart';
import '../../transactions/data/settlement_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import 'sync_backend.dart';
import 'sync_crypto.dart';

/// Live shared-book engine.
///
/// Virtual books are shared with a Wallet ID and a high-entropy secret. The
/// payloads are encrypted with that secret (see [SyncCrypto]), so a Wallet ID
/// alone is not enough to read data. [createVirtualBook] returns a single NAMU
/// key containing both parts; [joinVirtualBook] accepts that one string. The
/// older Wallet ID + password flow remains supported for existing books.
///
/// [syncNow] syncs the currently open book; [syncAllVirtualBooksQuietly] syncs
/// every joined virtual book on this phone and restores the open one. Both use
/// pull-then-push with per-record last-write-wins on `updated_at`: remote
/// records newer than the local copy replace it, then local records newer
/// than the remote copy are pushed. Trashed transactions sync as trash
/// (restorable on the other phone); purged ones sync as tombstones. Attachment
/// files stay on the device that received them.
class SharedBookService {
  SharedBookService({
    required this._database,
    required this._settings,
    required this._entities,
    required this._transactions,
    required this._organization,
    this._books,
    required this._backend,
    Future<String?> Function(String key)? readSecret,
    Future<void> Function(String key, String value)? writeSecret,
    Future<void> Function(String key)? deleteSecret,
  }) : _readSecret =
           readSecret ?? ((key) => const FlutterSecureStorage().read(key: key)),
       _writeSecret =
           writeSecret ??
           ((key, value) =>
               const FlutterSecureStorage().write(key: key, value: value)),
       _deleteSecret =
           deleteSecret ??
           ((key) => const FlutterSecureStorage().delete(key: key));

  final AppDatabase _database;
  final SettingsRepository _settings;

  /// Kept for API symmetry/future use; entity reads/writes during sync go
  /// through raw rows so remote timestamps are preserved exactly.
  final EntityRepository _entities;

  /// Kept for API symmetry/future use; reads during sync use raw rows so
  /// remote timestamps are preserved exactly.
  // ignore: unused_field
  final TransactionRepository _transactions;
  final OrganizationRepository _organization;
  final BooksRepository? _books;
  final SyncBackend _backend;
  final Future<String?> Function(String key) _readSecret;
  final Future<void> Function(String key, String value) _writeSecret;
  final Future<void> Function(String key) _deleteSecret;

  bool _syncInProgress = false;

  /// Book-isolation invariant: syncs run against the single live database
  /// connection, so the book whose wallet is being synced is tracked here.
  /// [syncNow] stamps it, [_guardBook] re-checks it before every apply/push,
  /// and any mismatch aborts loudly instead of mixing books. All books live
  /// in separate database files with separate sync settings, secrets (keyed
  /// by wallet) and server documents, so this is defense-in-depth.
  String? _syncingWallet;

  // Live (snapshot-driven) sync for the currently open book: Firestore
  // listeners wake a debounced syncNow as soon as any phone changes a
  // record, and the callback lets the UI refresh without reopening anything.
  final List<StreamSubscription<void>> _liveSubs = [];
  Timer? _liveDebounce;
  Timer? _liveRetryTimer;
  int _liveRetryAttempt = 0;
  int _liveGeneration = 0;
  void Function()? _liveOnChanged;

  /// Conflict rule: the record with the newest edit time wins. Equal times
  /// keep the local copy (identical content, or already-converged values).
  static bool remoteWins(int remoteMs, int? localMs) =>
      localMs == null || remoteMs > localMs;

  static int? _msOf(String? iso) {
    if (iso == null || iso.trim().isEmpty) return null;
    return DateTime.tryParse(iso)?.millisecondsSinceEpoch;
  }

  static String _isoOf(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

  Future<SharedBookState> state() async {
    final wallet = SyncIds.normalizeWalletId(
      await _settings.get(AppConstants.settingSyncWalletId),
    );
    final enabled =
        wallet != null &&
        (await _settings.get(AppConstants.settingSyncEnabled)) == '1';
    final lastRaw = await _settings.get(AppConstants.settingSyncLastSyncedAt);
    return SharedBookState(
      enabled: enabled,
      walletId: enabled ? wallet : null,
      lastSyncedAt: lastRaw == null
          ? null
          : DateTime.tryParse(lastRaw)?.toLocal(),
    );
  }

  /// Shares the currently open book: creates a Wallet ID, stores the salt +
  /// verifier remotely, remembers the password in secure storage, then does
  /// a first sync. Returns the formatted Wallet ID to hand to a friend.
  Future<String> shareCurrentBook({required String password}) async {
    if (password.length < 4) {
      throw ArgumentError(
        'Choose a book password of at least 4 characters — your friend '
        'will need it to open this book.',
      );
    }
    final current = await state();
    if (current.enabled) {
      throw StateError(
        'This book is already shared. Stop sharing it before sharing again.',
      );
    }
    if (!await _backend.ensureReady()) {
      throw const SyncNotConfiguredException();
    }
    String? wallet;
    RemoteBookMeta? meta;
    for (var attempt = 0; attempt < 5 && wallet == null; attempt++) {
      final candidate = SyncIds.normalizeWalletId(SyncIds.newWalletId())!;
      if (await _backend.fetchMeta(candidate) == null) {
        wallet = candidate;
      }
    }
    if (wallet == null) {
      throw StateError('Could not create a free Wallet ID. Try again.');
    }
    final salt = SyncCrypto.newSalt();
    final key = SyncCrypto.deriveKey(password, salt);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    String? displayName;
    final books = _books;
    if (books != null) {
      displayName = (await books.activeBook()).displayName;
    }
    meta = RemoteBookMeta(
      walletId: wallet,
      saltBase64: base64Encode(salt),
      verifier: SyncCrypto.makeVerifier(key),
      displayName: displayName,
      createdAtMs: nowMs,
      updatedAtMs: nowMs,
    );
    await _backend.saveMeta(meta);
    await _settings.setMany({
      AppConstants.settingSyncWalletId: wallet,
      AppConstants.settingSyncEnabled: '1',
      AppConstants.settingSyncSalt: meta.saltBase64,
    });
    await _writeSecret(_secretKey(wallet), password);
    if (books != null) {
      final active = await books.activeBook();
      await books.setWalletId(active.id, wallet);
      // A book that starts sharing is virtual from now on, never personal.
      await books.setKind(active.id, BookKind.virtual);
    }
    await syncNow();
    return SyncIds.formatWalletId(wallet);
  }

  /// Creates an empty virtual book, shares it immediately, and returns the
  /// single key the owner sends to everyone who should manage it. A random
  /// 256-bit secret is used when none is supplied — much stronger than a
  /// remembered password, and the joiner only has to paste one string.
  Future<({LedgerBook book, String key})> createVirtualBook({
    required String name,
    String? secret,
    String? memberName,
  }) async {
    final books = _books;
    if (books == null) {
      throw StateError('Creating a virtual book is unavailable right now.');
    }
    final effectiveSecret = secret ?? BookKeyCodec.newSecret();
    if (effectiveSecret.length < 4) {
      throw ArgumentError(
        'A virtual book needs a secret of at least 4 characters.',
      );
    }
    final created = await books.create(name, kind: BookKind.virtual);
    await books.switchTo(created);
    final formattedWallet = await shareCurrentBook(password: effectiveSecret);
    await _saveMemberName(memberName);
    final current = await books.byId(created.id) ?? created;
    return (
      book: current.copyWith(kind: BookKind.virtual),
      key: BookKeyCodec.encode(
        walletId: formattedWallet,
        secret: effectiveSecret,
      ),
    );
  }

  /// Joins a virtual book from the one key its owner shared.
  Future<LedgerBook> joinVirtualBook({
    required String key,
    String? memberName,
  }) async {
    final parts = BookKeyCodec.decode(key);
    return joinBook(
      walletIdInput: parts.formattedWalletId,
      password: parts.secret,
      memberName: memberName,
    );
  }

  /// Stores this phone's display name for the currently open book, when the
  /// user entered one while creating/joining it. Empty means "no name":
  /// transactions keep a null creator instead of a blank one.
  Future<void> _saveMemberName(String? memberName) async {
    final clean = memberName?.trim() ?? '';
    if (clean.isEmpty) return;
    await _settings.set(AppConstants.settingVirtualMemberName, clean);
  }

  /// The one-string key for any virtual book known on this phone, even when
  /// another book is open. The Wallet ID is in the registry and the secret is
  /// in this phone's secure storage under that Wallet ID.
  Future<String?> keyForBook(LedgerBook book) => _keyForWallet(book.walletId);

  Future<String?> _keyForWallet(String? rawWallet) async {
    final wallet = SyncIds.normalizeWalletId(rawWallet);
    if (wallet == null) return null;
    final secret = await _readSecret(_secretKey(wallet));
    if (secret == null || secret.isEmpty) return null;
    return BookKeyCodec.encode(walletId: wallet, secret: secret);
  }

  /// The one-string key for the currently open virtual book.
  Future<String?> currentBookKey() async {
    final current = await state();
    if (!current.enabled || current.walletId == null) return null;
    return _keyForWallet(current.walletId);
  }

  /// Best-effort sync of every joined virtual book on this phone, including
  /// books that are not currently open. The previously open book is restored
  /// afterwards, so this is safe to call on app start/resume.
  Future<Map<int, SyncResult>> syncAllVirtualBooksQuietly() async {
    final books = _books;
    if (books == null) return const {};
    late final LedgerBook original;
    try {
      original = await books.activeBook();
    } catch (_) {
      return const {};
    }
    final results = <int, SyncResult>{};
    try {
      final candidates = (await books.all())
          .where((b) => b.isVirtual && b.isShared)
          .toList(growable: false);
      for (final book in candidates) {
        try {
          if (book.id != (await books.activeBook()).id) {
            // Switch + sync strictly one book at a time; switching the live
            // database while a sync of the previous book is in flight is
            // exactly how books could mix, so wait it out first.
            while (_syncInProgress) {
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
            await books.switchTo(book);
          }
          final result = await syncNow();
          if (!result.alreadyRunning) results[book.id] = result;
        } catch (_) {
          // One offline/broken book must not stop the others.
        }
      }
    } catch (_) {
      // Offline or not configured: keep whatever succeeded so far.
    } finally {
      try {
        if ((await books.activeBook()).id != original.id) {
          await books.switchTo(original);
        }
      } catch (_) {
        // Best effort only; the next book switch repairs the active pointer.
      }
    }
    return results;
  }

  /// Joins a shared book by Wallet ID + password: creates a new local book
  /// mirroring the shared one, verifies the password against the stored
  /// verifier, then pulls everything down. Returns the created book.
  Future<LedgerBook> joinBook({
    required String walletIdInput,
    required String password,
    String? memberName,
  }) async {
    final wallet = SyncIds.normalizeWalletId(walletIdInput);
    if (wallet == null) {
      throw ArgumentError(
        'That Wallet ID does not look right. Check it and try again '
        '(it looks like XXXX-XXXX-XXXX).',
      );
    }
    final books = _books;
    if (books == null) {
      throw StateError('Joining a shared book is unavailable right now.');
    }
    if (await books.byWalletId(wallet) != null) {
      throw StateError('This shared book is already on this phone.');
    }
    if (!await _backend.ensureReady()) {
      throw const SyncNotConfiguredException();
    }
    final meta = await _backend.fetchMeta(wallet);
    if (meta == null) {
      throw StateError(
        'No shared book found for this Wallet ID. Ask the owner to check '
        'the ID they shared.',
      );
    }
    final salt = _decodeSalt(meta.saltBase64);
    final key = SyncCrypto.deriveKey(password, salt);
    if (!SyncCrypto.checkVerifier(key, meta.verifier)) {
      throw const SyncCryptoException(
        'Wrong book password for this Wallet ID.',
      );
    }
    final name = (meta.displayName != null && meta.displayName!.isNotEmpty)
        ? meta.displayName!
        : 'Shared book';
    final book = await books.create(name, kind: BookKind.virtual);
    await books.switchTo(book);
    await _settings.setMany({
      AppConstants.settingSyncWalletId: wallet,
      AppConstants.settingSyncEnabled: '1',
      AppConstants.settingSyncSalt: meta.saltBase64,
    });
    await _writeSecret(_secretKey(wallet), password);
    await books.setWalletId(book.id, wallet);
    await _saveMemberName(memberName);
    try {
      await syncNow();
    } catch (_) {
      // One retry: a transient network/auth hiccup on the first pull must not
      // leave a correctly joined book looking empty.
      await syncNow();
    }
    // Return the registry row as it now stands (with Wallet ID + kind), not
    // the stale object created before those were written.
    return (await books.byId(book.id)) ?? book;
  }

  /// Unlinks the currently open book from live sharing on this phone. The
  /// remote copy is left as-is (delete the `shared_books` document in
  /// Firestore to erase it server-side); local data is untouched.
  Future<void> stopSharingCurrentBook() async {
    final current = await state();
    final db = await _database.database;
    await db.delete(
      'settings',
      where: 'setting_key IN (?, ?, ?, ?, ?)',
      whereArgs: [
        AppConstants.settingSyncWalletId,
        AppConstants.settingSyncEnabled,
        AppConstants.settingSyncSalt,
        AppConstants.settingSyncLastSyncedAt,
        AppConstants.settingVirtualMemberName,
      ],
    );
    if (current.walletId != null) {
      await _deleteSecret(_secretKey(current.walletId!));
    }
    final books = _books;
    if (books != null) {
      final active = await books.activeBook();
      await books.setWalletId(active.id, null);
      await books.setKind(active.id, BookKind.personal);
    }
  }

  /// Pull-then-push sync for the currently open book. Safe to call often:
  /// unchanged records are skipped by timestamp comparison.
  Future<SyncResult> syncNow() async {
    if (_syncInProgress) {
      return const SyncResult(pulled: 0, pushed: 0, alreadyRunning: true);
    }
    final current = await state();
    if (!current.enabled || current.walletId == null) {
      throw StateError('This book is not shared. Open My books to share it.');
    }
    final wallet = current.walletId!;
    final password = await _readSecret(_secretKey(wallet));
    if (password == null || password.isEmpty) {
      throw StateError(
        'The book password is missing on this phone. Stop sharing and '
        're-join with the Wallet ID and password.',
      );
    }
    if (!await _backend.ensureReady()) {
      throw const SyncNotConfiguredException();
    }
    var saltBase64 = await _settings.get(AppConstants.settingSyncSalt);
    if (saltBase64 == null || saltBase64.isEmpty) {
      final meta = await _backend.fetchMeta(wallet);
      if (meta == null) {
        throw StateError(
          'This shared book no longer exists on the server. Stop sharing '
          'on this phone and ask the owner to share it again.',
        );
      }
      saltBase64 = meta.saltBase64;
      await _settings.set(AppConstants.settingSyncSalt, saltBase64);
    }
    final key = SyncCrypto.deriveKey(password, _decodeSalt(saltBase64));

    _syncInProgress = true;
    _syncingWallet = wallet;
    try {
      await _guardBook(wallet);
      final remoteEntities = await _backend.fetchRecords(wallet, 'entity');
      final remoteTransactions = await _backend.fetchRecords(
        wallet,
        'transaction',
      );
      final remoteQuickSpends = await _backend.fetchRecords(
        wallet,
        'quick_spend',
      );
      var pulled = 0;
      var failures = 0;
      Object? firstFailure;
      // Apply record-by-record: one damaged or undecodable record must never
      // abort the whole pull and hide every other entry in the book.
      await _guardBook(wallet);
      for (final record in remoteEntities) {
        try {
          if (await _applyEntityRecord(record, key)) pulled++;
        } catch (error) {
          failures++;
          firstFailure ??= error;
        }
      }
      final deferred = <RemoteRecord>[];
      for (final record in remoteTransactions) {
        try {
          final outcome = await _applyTransactionRecord(record, key);
          if (outcome.applied) {
            pulled++;
          } else if (outcome.deferred && !record.deleted) {
            deferred.add(record);
          }
        } catch (error) {
          failures++;
          firstFailure ??= error;
        }
      }
      // Transactions whose entity record was not applicable on the first
      // pass get one more chance before being counted as failed.
      for (final record in deferred) {
        try {
          final outcome = await _applyTransactionRecord(record, key);
          if (outcome.applied) {
            pulled++;
          } else {
            failures++;
          }
        } catch (error) {
          failures++;
          firstFailure ??= error;
        }
      }

      for (final record in remoteQuickSpends) {
        try {
          if (await _applyQuickSpendRecord(record, key)) pulled++;
        } catch (error) {
          failures++;
          firstFailure ??= error;
        }
      }

      await _ensureSyncIds('entities');
      await _ensureSyncIds('transactions');
      await _ensureSyncIds('quick_spends');

      final entityBySyncId = {for (final r in remoteEntities) r.syncId: r};
      final transactionBySyncId = {
        for (final r in remoteTransactions) r.syncId: r,
      };
      final quickSpendBySyncId = {
        for (final r in remoteQuickSpends) r.syncId: r,
      };
      final toPush = <RemoteRecord>[];

      for (final local in await _localEntityPayloads()) {
        final remote = entityBySyncId[local.syncId];
        if (remote != null && local.updatedAtMs <= remote.updatedAtMs) {
          continue;
        }
        toPush.add(
          RemoteRecord(
            syncId: local.syncId,
            kind: 'entity',
            updatedAtMs: local.updatedAtMs,
            enc: SyncCrypto.encryptJson(key, local.payload),
          ),
        );
      }
      for (final local in await _localTransactionPayloads()) {
        final remote = transactionBySyncId[local.syncId];
        if (remote != null && local.updatedAtMs <= remote.updatedAtMs) {
          continue;
        }
        toPush.add(
          RemoteRecord(
            syncId: local.syncId,
            kind: 'transaction',
            updatedAtMs: local.updatedAtMs,
            enc: SyncCrypto.encryptJson(key, local.payload),
          ),
        );
      }
      for (final local in await _localQuickSpendPayloads()) {
        final remote = quickSpendBySyncId[local.syncId];
        if (remote != null && local.updatedAtMs <= remote.updatedAtMs) {
          continue;
        }
        toPush.add(
          RemoteRecord(
            syncId: local.syncId,
            kind: 'quick_spend',
            updatedAtMs: local.updatedAtMs,
            enc: SyncCrypto.encryptJson(key, local.payload),
          ),
        );
      }
      for (final tombstone in await _localTombstones()) {
        final remote = tombstone.kind == 'entity'
            ? entityBySyncId[tombstone.syncId]
            : transactionBySyncId[tombstone.syncId];
        if (remote != null && tombstone.ms <= remote.updatedAtMs) continue;
        toPush.add(
          RemoteRecord(
            syncId: tombstone.syncId,
            kind: tombstone.kind,
            updatedAtMs: tombstone.ms,
            deleted: true,
          ),
        );
      }

      await _guardBook(wallet);
      await _backend.upsertRecords(wallet, toPush);
      if (failures > 0) {
        throw StateError(
          '$failures shared record(s) could not be applied on this phone '
          '($firstFailure). Everything else synced; tap Sync now to retry.',
        );
      }
      await _settings.set(
        AppConstants.settingSyncLastSyncedAt,
        DateTime.now().toUtc().toIso8601String(),
      );
      return SyncResult(pulled: pulled, pushed: toPush.length);
    } finally {
      _syncInProgress = false;
      _syncingWallet = null;
    }
  }

  /// Book-isolation guard: throws when the live database no longer holds
  /// the book [wallet] being synced (e.g. the user switched books mid-sync).
  /// Callers surface this like any sync failure and retry later; nothing is
  /// applied or pushed across books.
  Future<void> _guardBook(String wallet) async {
    if (_syncingWallet != null && _syncingWallet != wallet) {
      throw StateError(
        'Sync cancelled: another book is syncing on this phone. '
        'No data was mixed between books; tap Sync now to retry this book.',
      );
    }
    final current = await state();
    if (current.walletId != wallet) {
      throw StateError(
        'Sync cancelled: the open book changed while syncing. '
        'No data was mixed between books; tap Sync now to retry this book.',
      );
    }
  }

  /// Best-effort sync used by auto-sync hooks: never throws, so a flaky
  /// network can never break entering or editing a transaction. Returns the
  /// result on success (so callers can refresh the UI when anything changed)
  /// and null when the book is not shared or sync was skipped/failed.
  Future<SyncResult?> trySyncQuietly() async {
    try {
      final current = await state();
      if (!current.enabled) return null;
      return await syncNow();
    } catch (_) {
      // Offline or not configured: the next edit / manual sync retries.
      return null;
    }
  }

  /// Starts live sync for the currently open book: Firestore snapshot
  /// listeners on its entity/transaction/quick-spend collections deliver
  /// only the changed records, which are applied directly (delta pull) so
  /// the UI refreshes in place — no page reload or app restart needed.
  /// Anything the delta path cannot apply (missing entity yet, a sync
  /// already running, a damaged record) falls back to a debounced full
  /// [syncNow], and stream errors trigger an automatic resubscribe with
  /// backoff. Restarting (calling again after a book switch) replaces the
  /// previous listeners. No-op when the open book is not shared or sync is
  /// not configured.
  Future<void> startLiveSync({required void Function() onChanged}) async {
    stopLiveSync();
    final generation = ++_liveGeneration;
    _liveOnChanged = onChanged;
    final current = await state();
    if (!current.enabled || current.walletId == null) return;
    if (!await _backend.ensureReady()) return;
    if (generation != _liveGeneration) return; // superseded while awaiting
    final wallet = current.walletId!;
    for (final kind in const ['entity', 'transaction', 'quick_spend']) {
      _liveSubs.add(
        _backend.watchRecords(wallet, kind).listen((records) {
          _liveRetryAttempt = 0;
          unawaited(_handleLiveRecords(wallet, kind, records));
        }, onError: (_) => _scheduleLiveRestart(generation)),
      );
    }
  }

  /// Stops live listeners and any pending resubscribe (book switch, app
  /// dispose). Safe to call anytime.
  void stopLiveSync() {
    _liveGeneration++;
    _liveRetryTimer?.cancel();
    _liveRetryTimer = null;
    _liveDebounce?.cancel();
    _liveDebounce = null;
    for (final sub in _liveSubs) {
      unawaited(sub.cancel());
    }
    _liveSubs.clear();
    _liveOnChanged = null;
  }

  /// Resubscribes after a stream failure with capped exponential backoff
  /// (2s, 4s, 8s, … 30s). The periodic auto-sync covers the gap meanwhile,
  /// so a dropped listener can never silently end live updates for good.
  void _scheduleLiveRestart(int generation) {
    if (generation != _liveGeneration) return;
    final handler = _liveOnChanged;
    if (handler == null) return;
    _liveGeneration++;
    final myGeneration = _liveGeneration;
    _liveDebounce?.cancel();
    _liveDebounce = null;
    for (final sub in _liveSubs) {
      unawaited(sub.cancel());
    }
    _liveSubs.clear();
    final attempt = _liveRetryAttempt++;
    final seconds = attempt >= 4 ? 30 : (1 << attempt) * 2;
    _liveRetryTimer = Timer(Duration(seconds: seconds), () {
      if (myGeneration == _liveGeneration) {
        unawaited(startLiveSync(onChanged: handler));
      }
    });
  }

  /// Applies one snapshot's changed records directly. Deferred/failed
  /// records and busy states fall back to the debounced full sync.
  Future<void> _handleLiveRecords(
    String wallet,
    String kind,
    List<RemoteRecord> records,
  ) async {
    if (records.isEmpty) return;
    if (_syncInProgress) {
      _queueLiveSync();
      return;
    }
    if ((await state()).walletId != wallet) return; // book switched meanwhile
    final key = await _liveKey(wallet);
    if (key == null) {
      _queueLiveSync();
      return;
    }
    _syncInProgress = true;
    var pulled = 0;
    var failures = 0;
    final deferred = <RemoteRecord>[];
    try {
      for (final record in records) {
        try {
          switch (kind) {
            case 'entity':
              if (await _applyEntityRecord(record, key)) pulled++;
            case 'quick_spend':
              if (await _applyQuickSpendRecord(record, key)) pulled++;
            default:
              final outcome = await _applyTransactionRecord(record, key);
              if (outcome.applied) {
                pulled++;
              } else if (outcome.deferred && !record.deleted) {
                deferred.add(record);
              }
          }
        } catch (_) {
          failures++;
        }
      }
      for (final record in deferred) {
        try {
          final outcome = await _applyTransactionRecord(record, key);
          if (outcome.applied) {
            pulled++;
          } else {
            failures++;
          }
        } catch (_) {
          failures++;
        }
      }
    } finally {
      _syncInProgress = false;
    }
    if (pulled > 0) _liveOnChanged?.call();
    if (failures > 0) _queueLiveSync();
  }

  /// Encryption key for delta pulls, mirroring [syncNow]'s setup. Null when
  /// the secret/backend is unavailable (caller falls back to a full sync).
  Future<List<int>?> _liveKey(String wallet) async {
    try {
      final password = await _readSecret(_secretKey(wallet));
      if (password == null || password.isEmpty) return null;
      if (!await _backend.ensureReady()) return null;
      var saltBase64 = await _settings.get(AppConstants.settingSyncSalt);
      if (saltBase64 == null || saltBase64.isEmpty) {
        final meta = await _backend.fetchMeta(wallet);
        if (meta == null) return null;
        saltBase64 = meta.saltBase64;
        await _settings.set(AppConstants.settingSyncSalt, saltBase64);
      }
      return SyncCrypto.deriveKey(password, _decodeSalt(saltBase64));
    } catch (_) {
      return null;
    }
  }

  void _queueLiveSync() {
    _liveDebounce?.cancel();
    _liveDebounce = Timer(const Duration(milliseconds: 800), () async {
      final result = await trySyncQuietly();
      if (result != null && (result.pulled > 0 || result.pushed > 0)) {
        _liveOnChanged?.call();
      }
    });
  }

  // ------------------------------------------------------------------ pull

  Future<bool> _applyEntityRecord(RemoteRecord record, List<int> key) async {
    final db = await _database.database;
    final local = await _localRowMs(db, 'entities', record.syncId);
    if (!remoteWins(record.updatedAtMs, local)) return false;

    if (record.deleted) {
      await db.transaction((txn) async {
        final rows = await txn.query(
          'entities',
          columns: ['id'],
          where: 'sync_id = ?',
          whereArgs: [record.syncId],
          limit: 1,
        );
        if (rows.isEmpty) return;
        final localId = (rows.first['id'] as num).toInt();
        final countRows = await txn.rawQuery(
          'SELECT COUNT(*) AS c FROM transactions WHERE entity_id = ?',
          [localId],
        );
        final count = Sqflite.firstIntValue(countRows) ?? 0;
        if (count == 0) {
          await txn.delete('entities', where: 'id = ?', whereArgs: [localId]);
        } else {
          // History references it: archive instead of destroying data.
          await txn.update(
            'entities',
            {'is_archived': 1, 'updated_at': _isoOf(record.updatedAtMs)},
            where: 'id = ?',
            whereArgs: [localId],
          );
        }
      });
      return true;
    }

    final payload = SyncCrypto.decryptJson(key, record.enc);
    final groupId = await _groupIdForName(payload['groupName'] as String?);
    final row = <String, Object?>{
      'type': payload['type'],
      'name': payload['name'],
      'phone': payload['phone'],
      'email': payload['email'],
      'address': payload['address'],
      'notes': payload['notes'],
      'opening_balance_paise': payload['openingBalancePaise'] ?? 0,
      'opening_balance_type': payload['openingBalanceType'] ?? 'none',
      'credit_limit_paise': payload['creditLimitPaise'],
      'group_id': groupId,
      'is_archived': payload['isArchived'] == true ? 1 : 0,
      'sync_id': record.syncId,
      'created_by': payload['createdBy'],
      'created_at': payload['createdAt'],
      'updated_at': payload['updatedAt'],
    };
    final phones = payload['phones'] is List
        ? (payload['phones'] as List).map((e) => e.toString()).toList()
        : <String>[];
    await db.transaction((txn) async {
      final rows = await txn.query(
        'entities',
        columns: ['id'],
        where: 'sync_id = ?',
        whereArgs: [record.syncId],
        limit: 1,
      );
      final int localId;
      if (rows.isEmpty) {
        localId = await txn.insert('entities', row);
      } else {
        localId = (rows.first['id'] as num).toInt();
        await txn.update(
          'entities',
          row,
          where: 'id = ?',
          whereArgs: [localId],
        );
      }
      await txn.delete(
        'entity_phones',
        where: 'entity_id = ?',
        whereArgs: [localId],
      );
      var position = 0;
      final seen = <String>{};
      for (final phone in phones) {
        final clean = phone.trim();
        if (clean.isEmpty || !seen.add(clean)) continue;
        await txn.insert('entity_phones', {
          'entity_id': localId,
          'phone': clean,
          'position': position++,
        });
      }
    });
    return true;
  }

  /// `applied`: the record now matches the remote copy on this phone.
  /// `deferred`: it could not be applied yet because its entity record is
  /// not here — distinct from a plain skip when the local copy is newer.
  Future<({bool applied, bool deferred})> _applyTransactionRecord(
    RemoteRecord record,
    List<int> key,
  ) async {
    final db = await _database.database;
    final local = await _localRowMs(db, 'transactions', record.syncId);
    if (!remoteWins(record.updatedAtMs, local)) {
      return (applied: false, deferred: false);
    }

    if (record.deleted) {
      await db.transaction((txn) async {
        final rows = await txn.query(
          'transactions',
          columns: ['id'],
          where: 'sync_id = ?',
          whereArgs: [record.syncId],
          limit: 1,
        );
        if (rows.isEmpty) return;
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [(rows.first['id'] as num).toInt()],
        );
      });
      return (applied: true, deferred: false);
    }

    final payload = SyncCrypto.decryptJson(key, record.enc);
    final entitySyncId = payload['entitySyncId'] as String?;
    if (entitySyncId == null || entitySyncId.isEmpty) {
      return (applied: false, deferred: true);
    }
    final entityRows = await db.query(
      'entities',
      columns: ['id'],
      where: 'sync_id = ?',
      whereArgs: [entitySyncId],
      limit: 1,
    );
    if (entityRows.isEmpty) {
      // The entity record has not arrived (yet); the caller retries once,
      // and the next sync will apply it if it still has not.
      return (applied: false, deferred: true);
    }
    final entityId = (entityRows.first['id'] as num).toInt();

    final categoryId = await _categoryIdForName(
      payload['categoryName'] as String?,
    );
    final tagIds = <int>[];
    final tagNames = payload['tagNames'] is List
        ? (payload['tagNames'] as List).map((e) => e.toString())
        : const <String>[];
    for (final name in tagNames) {
      final tagId = await _tagIdForName(name);
      if (tagId != null) tagIds.add(tagId);
    }

    final row = <String, Object?>{
      'entity_id': entityId,
      'transaction_type': payload['type'],
      'amount_paise': payload['amountPaise'],
      'payment_mode': payload['paymentModeKey'] ?? 'other',
      'transaction_date': payload['date'],
      'transaction_time': payload['time'] ?? '00:00',
      'description': payload['description'],
      'location': payload['location'],
      'is_recoverable': payload['isRecoverable'] == true ? 1 : 0,
      'is_repayable': payload['isRepayable'] == true ? 1 : 0,
      'due_date': payload['dueDate'],
      'expected_return_date': payload['expectedReturnDate'],
      'category_id': categoryId,
      'currency_code': payload['currencyCode'] ?? 'INR',
      'original_amount_minor': payload['originalAmountMinor'],
      'currency_rate_micro': payload['currencyRateMicro'],
      'sync_id': record.syncId,
      'created_by': payload['createdBy'],
      'deleted_at': payload['deletedAt'],
      'created_at': payload['createdAt'],
      'updated_at': payload['updatedAt'],
    };
    await db.transaction((txn) async {
      final rows = await txn.query(
        'transactions',
        columns: ['id'],
        where: 'sync_id = ?',
        whereArgs: [record.syncId],
        limit: 1,
      );
      final int localId;
      if (rows.isEmpty) {
        localId = await txn.insert('transactions', row);
      } else {
        localId = (rows.first['id'] as num).toInt();
        await txn.update(
          'transactions',
          row,
          where: 'id = ?',
          whereArgs: [localId],
        );
      }
      await OrganizationRepository.replaceTags(txn, localId, tagIds);
      await SettlementRepository.reconcile(txn, localId);
    });
    return (applied: true, deferred: false);
  }

  Future<bool> _applyQuickSpendRecord(
    RemoteRecord record,
    List<int> key,
  ) async {
    final db = await _database.database;
    final local = await _localRowMs(db, 'quick_spends', record.syncId);
    if (!remoteWins(record.updatedAtMs, local)) return false;
    if (record.deleted) {
      await db.update(
        'quick_spends',
        {'is_deleted': 1, 'updated_at': _isoOf(record.updatedAtMs)},
        where: 'sync_id = ?',
        whereArgs: [record.syncId],
      );
      return true;
    }
    final payload = SyncCrypto.decryptJson(key, record.enc);
    final row = <String, Object?>{
      'sync_id': record.syncId,
      'label': payload['label'],
      'description': payload['description'],
      'icon_name': payload['iconName'] ?? 'payments',
      'amount_paise': payload['amountPaise'] ?? 0,
      'sort_order': payload['sortOrder'] ?? 0,
      'is_deleted': payload['isDeleted'] == true ? 1 : 0,
      'created_at': payload['createdAt'],
      'updated_at': payload['updatedAt'],
    };
    await db.transaction((txn) async {
      final rows = await txn.query(
        'quick_spends',
        columns: ['id'],
        where: 'sync_id = ?',
        whereArgs: [record.syncId],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        await txn.update(
          'quick_spends',
          row,
          where: 'id = ?',
          whereArgs: [(rows.first['id'] as num).toInt()],
        );
        return;
      }
      // No row with this sync ID yet — but a row with the same label may
      // exist (legacy NULL-identity seeds, or the same name created
      // independently on two phones). Adopt that row instead of inserting
      // a duplicate that would violate UNIQUE(label); last-write-wins then
      // decides by updated_at, exactly like other conflicts.
      final label = (payload['label'] as String?)?.trim();
      if (label != null && label.isNotEmpty) {
        final byLabel = await txn.query(
          'quick_spends',
          columns: ['id', 'updated_at'],
          where: 'LOWER(TRIM(label)) = ?',
          whereArgs: [label.toLowerCase()],
          limit: 1,
        );
        if (byLabel.isNotEmpty) {
          final existingMs = _msOf(byLabel.first['updated_at'] as String?);
          if (existingMs != null && existingMs >= record.updatedAtMs) {
            // Local copy is newer: keep it and adopt the remote identity so
            // future syncs match by ID; the push pass re-sends our values.
            await txn.update(
              'quick_spends',
              {'sync_id': record.syncId},
              where: 'id = ?',
              whereArgs: [(byLabel.first['id'] as num).toInt()],
            );
            return;
          }
          await txn.update(
            'quick_spends',
            row,
            where: 'id = ?',
            whereArgs: [(byLabel.first['id'] as num).toInt()],
          );
          return;
        }
      }
      await txn.insert('quick_spends', row);
    });
    return true;
  }

  // ------------------------------------------------------------------ push

  Future<List<_LocalPayload>> _localEntityPayloads() async {
    final db = await _database.database;
    final rows = await db.rawQuery('''
      SELECT e.*, g.name AS group_name
      FROM entities e
      LEFT JOIN entity_groups g ON g.id = e.group_id
      ORDER BY e.id ASC
    ''');
    final result = <_LocalPayload>[];
    for (final row in rows) {
      final syncId = (row['sync_id'] as String?)?.trim();
      if (syncId == null || syncId.isEmpty) continue;
      final localId = (row['id'] as num).toInt();
      final phoneRows = await db.query(
        'entity_phones',
        columns: ['phone'],
        where: 'entity_id = ?',
        whereArgs: [localId],
        orderBy: 'position ASC, id ASC',
      );
      final payload = <String, Object?>{
        'v': 1,
        'syncId': syncId,
        'type': row['type'],
        'name': row['name'],
        'phone': row['phone'],
        'email': row['email'],
        'address': row['address'],
        'notes': row['notes'],
        'openingBalancePaise': row['opening_balance_paise'],
        'openingBalanceType': row['opening_balance_type'],
        'creditLimitPaise': row['credit_limit_paise'],
        'groupName': row['group_name'],
        'phones': phoneRows
            .map((r) => r['phone'] as String? ?? '')
            .where((p) => p.isNotEmpty)
            .toList(),
        'createdBy': row['created_by'],
        'isArchived': ((row['is_archived'] as num?)?.toInt() ?? 0) == 1,
        'createdAt': row['created_at'],
        'updatedAt': row['updated_at'],
      };
      result.add(
        _LocalPayload(
          syncId: syncId,
          updatedAtMs: _msOf(row['updated_at'] as String?) ?? 0,
          payload: payload,
        ),
      );
    }
    return result;
  }

  Future<List<_LocalPayload>> _localTransactionPayloads() async {
    final db = await _database.database;
    final rows = await db.rawQuery('''
      SELECT t.*, e.sync_id AS entity_sync_id, c.name AS category_name
      FROM transactions t
      JOIN entities e ON e.id = t.entity_id
      LEFT JOIN categories c ON c.id = t.category_id
      ORDER BY t.id ASC
    ''');
    final ids = rows.map((r) => (r['id'] as num).toInt()).toList();
    final tagMap = await _organization.tagsForTransactions(ids);
    final result = <_LocalPayload>[];
    for (final row in rows) {
      final syncId = (row['sync_id'] as String?)?.trim();
      final entitySyncId = (row['entity_sync_id'] as String?)?.trim();
      if (syncId == null ||
          syncId.isEmpty ||
          entitySyncId == null ||
          entitySyncId.isEmpty) {
        continue;
      }
      final localId = (row['id'] as num).toInt();
      final payload = <String, Object?>{
        'v': 1,
        'syncId': syncId,
        'entitySyncId': entitySyncId,
        'type': row['transaction_type'],
        'amountPaise': row['amount_paise'],
        'paymentModeKey': row['payment_mode'],
        'date': row['transaction_date'],
        'time': row['transaction_time'],
        'description': row['description'],
        'location': row['location'],
        'isRecoverable': ((row['is_recoverable'] as num?)?.toInt() ?? 1) == 1,
        'isRepayable': ((row['is_repayable'] as num?)?.toInt() ?? 0) == 1,
        'dueDate': row['due_date'],
        'expectedReturnDate': row['expected_return_date'],
        'categoryName': row['category_name'],
        'tagNames': (tagMap[localId] ?? const []).map((t) => t.name).toList(),
        'currencyCode': row['currency_code'],
        'originalAmountMinor': row['original_amount_minor'],
        'currencyRateMicro': row['currency_rate_micro'],
        'createdBy': row['created_by'],
        'deletedAt': row['deleted_at'],
        'createdAt': row['created_at'],
        'updatedAt': row['updated_at'],
      };
      result.add(
        _LocalPayload(
          syncId: syncId,
          updatedAtMs: _msOf(row['updated_at'] as String?) ?? 0,
          payload: payload,
        ),
      );
    }
    return result;
  }

  Future<List<_LocalPayload>> _localQuickSpendPayloads() async {
    final db = await _database.database;
    if (!await _tableExists(db, 'quick_spends')) return const [];
    final rows = await db.query('quick_spends', orderBy: 'id ASC');
    final result = <_LocalPayload>[];
    for (final row in rows) {
      final syncId = (row['sync_id'] as String?)?.trim();
      if (syncId == null || syncId.isEmpty) continue;
      result.add(
        _LocalPayload(
          syncId: syncId,
          updatedAtMs: _msOf(row['updated_at'] as String?) ?? 0,
          payload: {
            'v': 1,
            'syncId': syncId,
            'label': row['label'],
            'description': row['description'],
            'iconName': row['icon_name'],
            'amountPaise': row['amount_paise'],
            'sortOrder': row['sort_order'],
            'isDeleted': ((row['is_deleted'] as num?)?.toInt() ?? 0) == 1,
            'createdAt': row['created_at'],
            'updatedAt': row['updated_at'],
          },
        ),
      );
    }
    return result;
  }

  static Future<bool> _tableExists(Database db, String table) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    return rows.isNotEmpty;
  }

  Future<List<_Tombstone>> _localTombstones() async {
    final db = await _database.database;
    final exists = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name = 'sync_tombstones'",
    );
    if (exists.isEmpty) return const [];
    final rows = await db.query('sync_tombstones');
    return rows
        .map(
          (r) => _Tombstone(
            syncId: r['sync_id'] as String,
            kind: r['kind'] as String,
            ms: _msOf(r['updated_at'] as String?) ?? 0,
          ),
        )
        .toList(growable: false);
  }

  Future<void> _ensureSyncIds(String table) async {
    final db = await _database.database;
    if (!await _tableExists(db, table)) return;
    final rows = await db.query(
      table,
      columns: ['id'],
      where: "sync_id IS NULL OR TRIM(sync_id) = ''",
    );
    for (final row in rows) {
      await db.update(
        table,
        {'sync_id': SyncIds.newSyncId()},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
  }

  // ---------------------------------------------------------------- helpers

  Future<int?> _localRowMs(Database db, String table, String syncId) async {
    final rows = await db.query(
      table,
      columns: ['updated_at'],
      where: 'sync_id = ?',
      whereArgs: [syncId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _msOf(rows.first['updated_at'] as String?);
  }

  Future<int?> _groupIdForName(String? name) async {
    final clean = name?.trim() ?? '';
    if (clean.isEmpty) return null;
    final existing = await _entities.groupByName(clean);
    if (existing != null) return existing.id;
    return _entities.createGroup(clean);
  }

  Future<int?> _categoryIdForName(String? name) async {
    final clean = name?.trim() ?? '';
    if (clean.isEmpty) return null;
    final existing = await _organization.categoryByName(clean);
    if (existing != null) return existing.id;
    return _organization.createCategory(clean);
  }

  Future<int?> _tagIdForName(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    final existing = await _organization.tagByName(clean);
    if (existing != null) return existing.id;
    return _organization.createTag(clean);
  }

  static String _secretKey(String normalizedWalletId) =>
      '${AppConstants.syncPasswordKeyPrefix}$normalizedWalletId';

  static List<int> _decodeSalt(String saltBase64) {
    try {
      return base64Decode(saltBase64);
    } catch (_) {
      throw StateError(
        'This shared book has damaged sync metadata. Ask the owner to '
        'share it again.',
      );
    }
  }
}

class _LocalPayload {
  const _LocalPayload({
    required this.syncId,
    required this.updatedAtMs,
    required this.payload,
  });

  final String syncId;
  final int updatedAtMs;
  final Map<String, Object?> payload;
}

class _Tombstone {
  const _Tombstone({
    required this.syncId,
    required this.kind,
    required this.ms,
  });

  final String syncId;
  final String kind;
  final int ms;
}

/// Whether the open book is shared, and when it last synced successfully.
class SharedBookState {
  const SharedBookState({
    required this.enabled,
    required this.walletId,
    required this.lastSyncedAt,
  });

  final bool enabled;

  /// Normalized Wallet ID (no dashes), or null when not shared.
  final String? walletId;
  final DateTime? lastSyncedAt;

  String? get formattedWalletId => SyncIds.formatWalletId(walletId);
}

class SyncResult {
  const SyncResult({
    required this.pulled,
    required this.pushed,
    this.alreadyRunning = false,
  });

  /// Records applied from the server in this pass.
  final int pulled;

  /// Records written to the server in this pass.
  final int pushed;
  final bool alreadyRunning;
}
