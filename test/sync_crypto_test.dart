import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/features/sync/data/sync_crypto.dart';

void main() {
  final salt = SyncCrypto.newSalt();

  group('SyncCrypto', () {
    test('payload round-trips through encrypt/decrypt', () {
      final key = SyncCrypto.deriveKey('book-password', salt);
      final plain = <String, Object?>{
        'syncId': 'abc-123',
        'name': 'Rahul',
        'amountPaise': 50000,
        'tags': ['a', 'b'],
      };
      final enc = SyncCrypto.encryptJson(key, plain);
      // Ciphertext must not leak plaintext.
      final joined = enc.values.join(' ');
      expect(joined.contains('Rahul'), isFalse);
      expect(joined.contains('50000'), isFalse);
      final decoded = SyncCrypto.decryptJson(key, enc);
      expect(decoded['name'], 'Rahul');
      expect(decoded['amountPaise'], 50000);
      expect(decoded['tags'], ['a', 'b']);
    });

    test('wrong password fails authentication', () {
      final key = SyncCrypto.deriveKey('right-password', salt);
      final wrongKey = SyncCrypto.deriveKey('wrong-password', salt);
      final enc = SyncCrypto.encryptJson(key, {'x': 1});
      expect(
        () => SyncCrypto.decryptJson(wrongKey, enc),
        throwsA(isA<SyncCryptoException>()),
      );
    });

    test('tampered ciphertext fails authentication', () {
      final key = SyncCrypto.deriveKey('book-password', salt);
      final enc = SyncCrypto.encryptJson(key, {'x': 'hello'});
      final cipher = base64Decode(enc['cipher']!);
      final tampered = Uint8List.fromList(cipher);
      tampered[0] ^= 0xff;
      final bad = {...enc, 'cipher': base64Encode(tampered)};
      expect(
        () => SyncCrypto.decryptJson(key, bad),
        throwsA(isA<SyncCryptoException>()),
      );
    });

    test('verifier accepts the right password and rejects others', () {
      final key = SyncCrypto.deriveKey('book-password', salt);
      final verifier = SyncCrypto.makeVerifier(key);
      expect(SyncCrypto.checkVerifier(key, verifier), isTrue);
      final otherKey = SyncCrypto.deriveKey('nope-nope', salt);
      expect(SyncCrypto.checkVerifier(otherKey, verifier), isFalse);
    });

    test('each encryption uses a fresh nonce', () {
      final key = SyncCrypto.deriveKey('book-password', salt);
      final a = SyncCrypto.encryptJson(key, {'x': 1});
      final b = SyncCrypto.encryptJson(key, {'x': 1});
      expect(a['nonce'], isNot(b['nonce']));
      expect(a['cipher'], isNot(b['cipher']));
    });
  });
}
