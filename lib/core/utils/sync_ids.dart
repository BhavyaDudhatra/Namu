import 'dart:math';
import 'dart:typed_data';

/// Identifiers used by live shared-book sync.
///
/// * A **sync ID** is a random UUIDv4 that permanently identifies one entity
///   or transaction across devices. Local SQLite autoincrement IDs differ on
///   every phone, so sync never uses them as identity — only as local keys.
/// * A **Wallet ID** is the human-shareable name of a shared book
///   (`XXXX-XXXX-XXXX`). It is only an address: the book password is what
///   actually protects the data (payloads are encrypted with it).
class SyncIds {
  SyncIds._();

  static final Random _random = Random.secure();

  /// Characters that are unambiguous when read aloud or typed by hand
  /// (no `0/O` or `1/I/L` confusion).
  static const String walletAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  static const int walletLength = 12;

  /// A new random UUIDv4, used as the stable cross-device record ID.
  static String newSyncId() {
    final bytes = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      bytes[i] = _random.nextInt(256);
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 1
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  /// A new shareable Wallet ID such as `K7P2-9XQM-4B8T`.
  static String newWalletId() {
    final chars = StringBuffer();
    for (var i = 0; i < walletLength; i++) {
      if (i > 0 && i % 4 == 0) chars.write('-');
      chars.write(walletAlphabet[_random.nextInt(walletAlphabet.length)]);
    }
    return chars.toString();
  }

  /// Normalizes any user-entered Wallet ID (dashes/spaces/case ignored) to
  /// the canonical document form, or returns null when it cannot be one.
  static String? normalizeWalletId(String? raw) {
    if (raw == null) return null;
    final clean = raw.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
    if (clean.length != walletLength) return null;
    for (final unit in clean.codeUnits) {
      if (!walletAlphabet.contains(String.fromCharCode(unit))) return null;
    }
    return clean;
  }

  static bool isValidWalletId(String? raw) => normalizeWalletId(raw) != null;

  /// Display form with grouping dashes, e.g. `K7P2-9XQM-4B8T`.
  static String formatWalletId(String? raw) {
    final clean = normalizeWalletId(raw);
    if (clean == null) return (raw ?? '').trim();
    return '${clean.substring(0, 4)}-${clean.substring(4, 8)}-'
        '${clean.substring(8, 12)}';
  }
}
