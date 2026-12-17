import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/services/encrypted_backup_service.dart';

/// Password-based encryption for shared-book payloads.
///
/// The Wallet ID only *addresses* a book in Firestore; confidentiality and
/// password verification come from encryption: a 32-byte key is derived from
/// the book password with PBKDF2-HMAC-SHA256 (100k iterations, per-book salt
/// stored beside the Wallet ID), each payload is ChaCha20-encrypted with a
/// fresh nonce, and an HMAC-SHA256 (encrypt-then-MAC) makes a wrong password
/// or any tampering fail authentication instead of producing garbage data.
/// This reuses the exact primitives already proven for encrypted backups.
class SyncCrypto {
  SyncCrypto._();

  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int iterations = EncryptedBackupService.defaultIterations;

  static const String _verifierPlaintext = 'NAMU-SHARED-BOOK-v1';
  static const String _context = 'namu-sync-v1';

  static Uint8List newSalt() {
    final random = Random.secure();
    return Uint8List.fromList(
      List.generate(saltLength, (_) => random.nextInt(256)),
    );
  }

  static Uint8List deriveKey(String password, List<int> salt) {
    if (password.isEmpty) {
      throw ArgumentError('Book password cannot be empty.');
    }
    return EncryptedBackupService.pbkdf2(
      utf8.encode(password),
      salt,
      iterations,
      32,
    );
  }

  /// Encrypts a JSON payload object into `{nonce, mac, cipher}` base64 parts.
  static Map<String, String> encryptJson(
    List<int> key,
    Map<String, Object?> plain,
  ) {
    final random = Random.secure();
    final nonce = Uint8List.fromList(
      List.generate(nonceLength, (_) => random.nextInt(256)),
    );
    final cipher = EncryptedBackupService.chacha20Crypt(
      key,
      nonce,
      utf8.encode(jsonEncode(plain)),
    );
    final mac = _mac(key, nonce, cipher);
    return {
      'nonce': base64Encode(nonce),
      'mac': base64Encode(mac),
      'cipher': base64Encode(cipher),
    };
  }

  /// Decrypts a payload produced by [encryptJson]. Throws
  /// [SyncCryptoException] on a wrong password or damaged/tampered data.
  static Map<String, Object?> decryptJson(
    List<int> key,
    Map<String, Object?> enc,
  ) {
    final nonce = _decode(enc['nonce']);
    final mac = _decode(enc['mac']);
    final cipher = _decode(enc['cipher']);
    if (nonce == null ||
        mac == null ||
        cipher == null ||
        nonce.length != nonceLength) {
      throw const SyncCryptoException(
        'Shared-book data is damaged. Sync again or contact the book owner.',
      );
    }
    final expected = _mac(key, nonce, cipher);
    if (!_constantTimeEquals(mac, expected)) {
      throw const SyncCryptoException(
        'Wrong book password, or the shared data was damaged.',
      );
    }
    final plain = EncryptedBackupService.chacha20Crypt(key, nonce, cipher);
    try {
      final decoded = jsonDecode(utf8.decode(plain));
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {
      // Fall through to the damaged-data error below.
    }
    throw const SyncCryptoException(
      'Shared-book data is damaged. Sync again or contact the book owner.',
    );
  }

  /// A tiny known-plaintext proof stored with the book metadata so a joining
  /// device can verify the password before downloading anything else.
  static Map<String, String> makeVerifier(List<int> key) =>
      encryptJson(key, {'ok': _verifierPlaintext});

  static bool checkVerifier(List<int> key, Map<String, Object?> verifier) {
    try {
      return decryptJson(key, verifier)['ok'] == _verifierPlaintext;
    } on SyncCryptoException {
      return false;
    }
  }

  static List<int> _mac(List<int> key, List<int> nonce, List<int> cipher) {
    return Hmac(
      sha256,
      key,
    ).convert([...ascii.encode(_context), ...nonce, ...cipher]).bytes;
  }

  static Uint8List? _decode(Object? value) {
    if (value is! String || value.isEmpty) return null;
    try {
      return base64Decode(value);
    } catch (_) {
      return null;
    }
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

class SyncCryptoException implements Exception {
  const SyncCryptoException(this.message);

  final String message;

  @override
  String toString() => message;
}
