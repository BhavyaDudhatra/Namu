/// Whether a book is a private local ledger or a shared virtual ledger.
///
/// Personal books never leave this device. Virtual books are created by one
/// person, joined by others with a NAMU book key, and synced across all their
/// phones. Both are ordinary books with their own SQLite file — only the
/// intent and sync state differ.
enum BookKind { personal, virtual }

/// One ledger book. Each book lives in its own SQLite file; the default
/// book keeps the original `namu.db` file so existing installs upgrade
/// seamlessly with no data movement.
class LedgerBook {
  const LedgerBook({
    required this.id,
    required this.name,
    required this.fileName,
    required this.createdAt,
    this.isDefault = false,
    this.walletId,
    this.kind = BookKind.personal,
  });

  final int id;
  final String name;

  /// Database file name inside the app databases directory.
  final String fileName;
  final DateTime createdAt;
  final bool isDefault;

  /// Normalized Wallet ID when this book is live-shared (owner or joined),
  /// otherwise null. The book password itself never lives here.
  final String? walletId;

  /// Explicit kind from the registry. Older rows with a Wallet ID are
  /// treated as virtual even before the migration backfills them.
  final BookKind kind;

  bool get isVirtual => kind == BookKind.virtual;

  bool get isPersonal => kind == BookKind.personal;

  bool get isShared => walletId != null && walletId!.trim().isNotEmpty;

  String get displayName => name.trim().isEmpty ? 'Untitled book' : name.trim();

  LedgerBook copyWith({
    String? name,
    String? walletId,
    BookKind? kind,
    bool clearWalletId = false,
  }) {
    return LedgerBook(
      id: id,
      name: name ?? this.name,
      fileName: fileName,
      createdAt: createdAt,
      isDefault: isDefault,
      walletId: clearWalletId ? null : (walletId ?? this.walletId),
      kind: kind ?? this.kind,
    );
  }

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'file_name': fileName,
    'created_at': createdAt.toUtc().toIso8601String(),
    'is_default': isDefault ? 1 : 0,
    'wallet_id': walletId,
    'kind': kind.name,
  };

  factory LedgerBook.fromMap(Map<String, Object?> map) {
    return LedgerBook(
      id: (map['id'] as num?)?.toInt() ?? 0,
      name: (map['name'] as String?) ?? '',
      fileName: (map['file_name'] as String?) ?? '',
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      isDefault: ((map['is_default'] as num?)?.toInt() ?? 0) == 1,
      walletId: (map['wallet_id'] as String?)?.trim().isNotEmpty == true
          ? (map['wallet_id'] as String).trim()
          : null,
      kind: BookKind.values.firstWhere(
        (k) => k.name == map['kind'],
        orElse: () => (map['wallet_id'] as String?)?.trim().isNotEmpty == true
            ? BookKind.virtual
            : BookKind.personal,
      ),
    );
  }
}
