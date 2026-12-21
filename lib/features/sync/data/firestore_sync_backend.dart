import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/services/firebase_bootstrap.dart';
import 'sync_backend.dart';

/// Firestore implementation of [SyncBackend].
///
/// Data layout (see firestore.rules at the repo root):
/// `shared_books/{WALLETID}` — metadata (salt + verifier + name)
/// `shared_books/{WALLETID}/entities/{syncId}` — encrypted entity records
/// `shared_books/{WALLETID}/transactions/{syncId}` — encrypted transactions
///
/// Rules restrict access to anonymous-signed-in app users; the book password
/// encryption is what keeps the contents private (see SyncCrypto).
class FirestoreSyncBackend implements SyncBackend {
  FirestoreSyncBackend({FirebaseFirestore? firestore})
    : _providedFirestore = firestore;

  final FirebaseFirestore? _providedFirestore;

  /// Lazy: touching `FirebaseFirestore.instance` before initialization
  /// throws, and this backend must be constructible while Firebase is not
  /// configured at all (the app stays fully offline then). Every public
  /// method runs only after [ensureReady], by which point the instance
  /// exists.
  FirebaseFirestore get _firestore =>
      _providedFirestore ?? FirebaseFirestore.instance;

  static CollectionReference<Map<String, dynamic>> _books(
    FirebaseFirestore firestore,
  ) => firestore.collection('shared_books');

  DocumentReference<Map<String, dynamic>> _metaDoc(String walletId) =>
      _books(_firestore).doc(walletId);

  /// Firestore collection names are **plural** (`entities`, `transactions`)
  /// and must match `firestore.rules` exactly — an unmatched subcollection is
  /// denied by default, which silently breaks every real-device record
  /// push/pull while metadata (join verification) still works. The sync
  /// engine's record kinds stay singular (`entity`/`transaction`).
  static String collectionNameForKind(String kind) => switch (kind) {
    'entity' || 'entities' => 'entities',
    'transaction' || 'transactions' => 'transactions',
    'quick_spend' || 'quick_spends' => 'quick_spends',
    _ => kind,
  };

  CollectionReference<Map<String, dynamic>> _records(
    String walletId,
    String kind,
  ) => _metaDoc(walletId).collection(collectionNameForKind(kind));

  @override
  Future<bool> ensureReady() => FirebaseBootstrap.ensureSignedInAnonymously();

  /// Every Firestore call is authenticated first. A cold-start auth race can
  /// make the very first request look anonymous, so retry exactly once after
  /// re-establishing the token when rules report `permission-denied`.
  Future<T> _authed<T>(Future<T> Function() operation) async {
    if (!await ensureReady()) {
      throw const SyncNotConfiguredException();
    }
    try {
      return await operation();
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied') rethrow;
      if (!await ensureReady()) rethrow;
      return operation();
    }
  }

  @override
  Future<RemoteBookMeta?> fetchMeta(String walletId) => _authed(() async {
    final doc = await _metaDoc(walletId).get();
    if (!doc.exists) return null;
    return RemoteBookMeta.fromMap(doc.data() ?? const {});
  });

  @override
  Future<void> saveMeta(RemoteBookMeta meta) => _authed(() async {
    await _metaDoc(meta.walletId).set({
      ...meta.toMap(),
      'updatedAtServer': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  });

  @override
  Future<List<RemoteRecord>> fetchRecords(String walletId, String kind) =>
      _authed(() async {
        final snapshot = await _records(walletId, kind).get();
        return snapshot.docs
            .map((doc) => RemoteRecord.fromMap(doc.id, doc.data()))
            .toList(growable: false);
      });

  @override
  Stream<List<RemoteRecord>> watchRecords(String walletId, String kind) =>
      _records(walletId, kind).snapshots().map(
        (snapshot) => [
          for (final change in snapshot.docChanges)
            switch (change.type) {
              DocumentChangeType.added || DocumentChangeType.modified =>
                RemoteRecord.fromMap(change.doc.id, change.doc.data() ?? {}),
              DocumentChangeType.removed => RemoteRecord(
                syncId: change.doc.id,
                kind: kind,
                // Removal time is the only sane last-write clock available;
                // it makes the tombstone win over any stale local copy.
                updatedAtMs: DateTime.now().millisecondsSinceEpoch,
                deleted: true,
              ),
            },
        ],
      );

  @override
  Future<void> upsertRecords(String walletId, List<RemoteRecord> records) =>
      _authed(() async {
        if (records.isEmpty) return;
        // Firestore batches cap at 500 operations; stay safely below.
        for (var start = 0; start < records.length; start += 400) {
          final end = (start + 400) > records.length
              ? records.length
              : start + 400;
          final batch = _firestore.batch();
          for (final record in records.sublist(start, end)) {
            batch.set(
              _records(walletId, record.kind).doc(record.syncId),
              record.toMap(),
              SetOptions(merge: true),
            );
          }
          await batch.commit();
        }
      });
}
