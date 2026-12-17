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

  CollectionReference<Map<String, dynamic>> _records(
    String walletId,
    String kind,
  ) => _metaDoc(walletId).collection(kind);

  @override
  Future<bool> ensureReady() => FirebaseBootstrap.ensureSignedInAnonymously();

  @override
  Future<RemoteBookMeta?> fetchMeta(String walletId) async {
    final doc = await _metaDoc(walletId).get();
    if (!doc.exists) return null;
    return RemoteBookMeta.fromMap(doc.data() ?? const {});
  }

  @override
  Future<void> saveMeta(RemoteBookMeta meta) async {
    await _metaDoc(meta.walletId).set({
      ...meta.toMap(),
      'updatedAtServer': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<List<RemoteRecord>> fetchRecords(String walletId, String kind) async {
    final snapshot = await _records(walletId, kind).get();
    return snapshot.docs
        .map((doc) => RemoteRecord.fromMap(doc.id, doc.data()))
        .toList(growable: false);
  }

  @override
  Future<void> upsertRecords(
    String walletId,
    List<RemoteRecord> records,
  ) async {
    if (records.isEmpty) return;
    // Firestore batches cap at 500 operations; stay safely below.
    for (var start = 0; start < records.length; start += 400) {
      final end = (start + 400) > records.length ? records.length : start + 400;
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
  }
}
