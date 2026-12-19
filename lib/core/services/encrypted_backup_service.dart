import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'backup_service.dart';

/// Password-encrypted NAMU backups.
///
/// Format v1: `NAMUENC1 || salt(16) || nonce(12) || HMAC-SHA256(32) ||
/// ChaCha20 ciphertext`, where the key is PBKDF2-HMAC-SHA256(password, salt)
/// and the MAC covers the header plus ciphertext (encrypt-then-MAC). The
/// plaintext is the ordinary `.namu.zip` backup archive. Everything stays
/// on-device; no key material is ever stored by the app.
class EncryptedBackupService {
  EncryptedBackupService(this._backup);

  final BackupService _backup;

  static const String formatMagic = 'NAMUENC1';
  static const int defaultIterations = 100000;

  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _macLength = 32;
  static const int _headerLength = 8 + _saltLength + _nonceLength;

  Future<Uint8List> createEncryptedBackupBytes(String password) async {
    final zip = await _backup.createBackupBytes();
    return encryptBytes(zip, password);
  }

  Future<RestoreResult> restoreEncryptedBytes(
    Uint8List bytes,
    String password, {
    bool makeSafetyBackup = true,
  }) async {
    final zip = decryptBytes(bytes, password);
    return _backup.restore(bytes: zip, makeSafetyBackup: makeSafetyBackup);
  }

  static Uint8List encryptBytes(
    Uint8List plain,
    String password, {
    int iterations = defaultIterations,
    List<int>? salt,
    List<int>? nonce,
  }) {
    if (password.isEmpty) {
      throw BackupException('Password cannot be empty.');
    }
    final random = Random.secure();
    final saltBytes =
        salt ??
        Uint8List.fromList(
          List.generate(_saltLength, (_) => random.nextInt(256)),
        );
    final nonceBytes =
        nonce ??
        Uint8List.fromList(
          List.generate(_nonceLength, (_) => random.nextInt(256)),
        );
    if (saltBytes.length != _saltLength || nonceBytes.length != _nonceLength) {
      throw ArgumentError('Invalid salt or nonce length.');
    }
    final key = pbkdf2(utf8.encode(password), saltBytes, iterations, 32);
    final cipher = chacha20Crypt(key, nonceBytes, plain);
    final header = Uint8List.fromList([
      ...ascii.encode(formatMagic),
      ...saltBytes,
      ...nonceBytes,
    ]);
    final mac = Hmac(sha256, key).convert([...header, ...cipher]).bytes;
    return Uint8List.fromList([...header, ...mac, ...cipher]);
  }

  static Uint8List decryptBytes(Uint8List bytes, String password) {
    if (bytes.length < _headerLength + _macLength) {
      throw BackupException('This is not an encrypted NAMU backup file.');
    }
    final header = bytes.sublist(0, _headerLength);
    final magic = ascii.decode(header.sublist(0, 8), allowInvalid: true);
    if (magic != formatMagic) {
      throw BackupException('This is not an encrypted NAMU backup file.');
    }
    final salt = header.sublist(8, 8 + _saltLength);
    final nonce = header.sublist(8 + _saltLength, _headerLength);
    final mac = bytes.sublist(_headerLength, _headerLength + _macLength);
    final cipher = bytes.sublist(_headerLength + _macLength);
    final key = pbkdf2(utf8.encode(password), salt, defaultIterations, 32);
    final expected = Hmac(sha256, key).convert([...header, ...cipher]).bytes;
    if (!_constantTimeEquals(mac, expected)) {
      throw BackupException(
        'Wrong password, or the encrypted backup is damaged.',
      );
    }
    return chacha20Crypt(key, nonce, cipher);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  /// PBKDF2-HMAC-SHA256 (RFC 2898). Exposed for regression tests.
  static Uint8List pbkdf2(
    List<int> password,
    List<int> salt,
    int iterations,
    int dkLen,
  ) {
    final hmac = Hmac(sha256, password);
    final out = <int>[];
    var blockIndex = 1;
    while (out.length < dkLen) {
      var u = hmac.convert([
        ...salt,
        (blockIndex >> 24) & 0xff,
        (blockIndex >> 16) & 0xff,
        (blockIndex >> 8) & 0xff,
        blockIndex & 0xff,
      ]).bytes;
      final t = List<int>.from(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      out.addAll(t);
      blockIndex++;
    }
    return Uint8List.fromList(out.sublist(0, dkLen));
  }

  /// ChaCha20 stream cipher (RFC 8439) with a 96-bit nonce. Encryption and
  /// decryption are the same operation. Exposed for regression tests.
  static Uint8List chacha20Crypt(
    List<int> key,
    List<int> nonce,
    List<int> data, {
    int counter = 0,
  }) {
    if (key.length != 32) throw ArgumentError('ChaCha20 key must be 32 bytes.');
    if (nonce.length != 12) {
      throw ArgumentError('ChaCha20 nonce must be 12 bytes.');
    }
    final state = Uint32List(16);
    state[0] = 0x61707865;
    state[1] = 0x3320646e;
    state[2] = 0x79622d32;
    state[3] = 0x6b206574;
    for (var i = 0; i < 8; i++) {
      state[4 + i] = _le32(key, i * 4);
    }
    state[12] = counter & 0xffffffff;
    for (var i = 0; i < 3; i++) {
      state[13 + i] = _le32(nonce, i * 4);
    }

    final out = Uint8List(data.length);
    var blockIndex = 0;
    while (blockIndex * 64 < data.length) {
      final block = _chachaBlock(state, (counter + blockIndex) & 0xffffffff);
      final offset = blockIndex * 64;
      final take = min(64, data.length - offset);
      for (var i = 0; i < take; i++) {
        out[offset + i] = data[offset + i] ^ block[i];
      }
      blockIndex++;
    }
    return out;
  }

  static Uint8List _chachaBlock(Uint32List state, int counter) {
    final working = Uint32List.fromList(state);
    working[12] = counter;
    for (var round = 0; round < 10; round++) {
      _quarterRound(working, 0, 4, 8, 12);
      _quarterRound(working, 1, 5, 9, 13);
      _quarterRound(working, 2, 6, 10, 14);
      _quarterRound(working, 3, 7, 11, 15);
      _quarterRound(working, 0, 5, 10, 15);
      _quarterRound(working, 1, 6, 11, 12);
      _quarterRound(working, 2, 7, 8, 13);
      _quarterRound(working, 3, 4, 9, 14);
    }
    final out = Uint32List(16);
    for (var i = 0; i < 16; i++) {
      out[i] = (working[i] + state[i]) & 0xffffffff;
    }
    final bytes = Uint8List(64);
    for (var i = 0; i < 16; i++) {
      bytes[i * 4] = out[i] & 0xff;
      bytes[i * 4 + 1] = (out[i] >> 8) & 0xff;
      bytes[i * 4 + 2] = (out[i] >> 16) & 0xff;
      bytes[i * 4 + 3] = (out[i] >> 24) & 0xff;
    }
    return bytes;
  }

  static void _quarterRound(Uint32List x, int a, int b, int c, int d) {
    x[a] = (x[a] + x[b]) & 0xffffffff;
    x[d] ^= x[a];
    x[d] = _rotl(x[d], 16);
    x[c] = (x[c] + x[d]) & 0xffffffff;
    x[b] ^= x[c];
    x[b] = _rotl(x[b], 12);
    x[a] = (x[a] + x[b]) & 0xffffffff;
    x[d] ^= x[a];
    x[d] = _rotl(x[d], 8);
    x[c] = (x[c] + x[d]) & 0xffffffff;
    x[b] ^= x[c];
    x[b] = _rotl(x[b], 7);
  }

  static int _rotl(int value, int shift) =>
      ((value << shift) | (value >> (32 - shift))) & 0xffffffff;

  static int _le32(List<int> bytes, int offset) =>
      bytes[offset] |
      (bytes[offset + 1] << 8) |
      (bytes[offset + 2] << 16) |
      (bytes[offset + 3] << 24);
}
