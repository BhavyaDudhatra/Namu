/// Storage contract for live shared books.
///
/// Firestore is the production backend, but the sync engine only talks to
/// this interface, which keeps the merge logic testable with an in-memory
/// fake and keeps NAMU's offline core untouched when sync is not configured.
///
/// Layout for a Wallet ID `W`:
/// * book metadata document (salt, password verifier, display name)
/// * `entities` documents keyed by entity sync ID
/// * `transactions` documents keyed by Transaction ID (sync ID)
///
/// Record payloads travel encrypted (see SyncCrypto); only routing metadata
/// (sync ID, kind, updated-at milliseconds, tombstone flag) is plaintext so
/// last-write-wins can be decided without decrypting everything first.
abstract class SyncBackend {
  /// True when the backend is configured and signed in (anonymously for
  /// Firestore). False means "not set up yet", never a fatal error: NAMU
  /// must keep working fully offline.
  Future<bool> ensureReady();

  Future<RemoteBookMeta?> fetchMeta(String walletId);

  Future<void> saveMeta(RemoteBookMeta meta);

  Future<List<RemoteRecord>> fetchRecords(String walletId, String kind);

  Future<void> upsertRecords(String walletId, List<RemoteRecord> records);

  /// Live change notifications for one record collection: emits the records
  /// changed since the previous snapshot (initial snapshot included) so the
  /// app can apply just those deltas immediately instead of waiting for a
  /// refresh or re-fetching everything.
  Stream<List<RemoteRecord>> watchRecords(String walletId, String kind);
}

/// Book metadata stored next to a Wallet ID. Contains the password salt and
/// an encrypted verifier — never the password or its hash-equivalent key.
class RemoteBookMeta {
  const RemoteBookMeta({
    required this.walletId,
    required this.saltBase64,
    required this.verifier,
    this.displayName,
    this.createdAtMs = 0,
    this.updatedAtMs = 0,
  });

  final String walletId;
  final String saltBase64;
  final Map<String, String> verifier;
  final String? displayName;
  final int createdAtMs;
  final int updatedAtMs;

  Map<String, Object?> toMap() => {
    'walletId': walletId,
    'salt': saltBase64,
    'verifier': verifier,
    'displayName': displayName,
    'createdAtMs': createdAtMs,
    'updatedAtMs': updatedAtMs,
  };

  factory RemoteBookMeta.fromMap(Map<String, Object?> map) {
    final rawVerifier = map['verifier'];
    final verifier = <String, String>{};
    if (rawVerifier is Map) {
      rawVerifier.forEach((key, value) {
        verifier[key.toString()] = value.toString();
      });
    }
    return RemoteBookMeta(
      walletId: (map['walletId'] as String?) ?? '',
      saltBase64: (map['salt'] as String?) ?? '',
      verifier: verifier,
      displayName: (map['displayName'] as String?)?.trim().isNotEmpty == true
          ? (map['displayName'] as String).trim()
          : null,
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// One encrypted entity/transaction document (or a tombstone).
class RemoteRecord {
  const RemoteRecord({
    required this.syncId,
    required this.kind,
    required this.updatedAtMs,
    this.deleted = false,
    this.enc = const {},
  });

  final String syncId;

  /// `entity` or `transaction`.
  final String kind;

  /// Last-write-wins clock: epoch milliseconds of the last local edit.
  final int updatedAtMs;

  /// True for permanent-deletion tombstones (purge / entity delete / merge).
  final bool deleted;

  /// Encrypted payload parts (`nonce`/`mac`/`cipher`); empty for tombstones.
  final Map<String, String> enc;

  Map<String, Object?> toMap() => {
    'syncId': syncId,
    'kind': kind,
    'updatedAtMs': updatedAtMs,
    'deleted': deleted,
    'enc': enc,
  };

  factory RemoteRecord.fromMap(String docId, Map<String, Object?> map) {
    final rawEnc = map['enc'];
    final enc = <String, String>{};
    if (rawEnc is Map) {
      rawEnc.forEach((key, value) {
        enc[key.toString()] = value.toString();
      });
    }
    return RemoteRecord(
      syncId: (map['syncId'] as String?) ?? docId,
      kind: (map['kind'] as String?) ?? '',
      updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
      deleted: map['deleted'] == true,
      enc: enc,
    );
  }
}

/// Thrown when live sync is used before Firebase has been configured.
class SyncNotConfiguredException implements Exception {
  const SyncNotConfiguredException([
    this.message =
        'Live sync is not configured yet. Add your Firebase project '
        '(see the setup steps in My books > Share this book).',
  ]);

  final String message;

  @override
  String toString() => message;
}
