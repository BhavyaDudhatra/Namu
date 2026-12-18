import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/utils/book_key.dart';
import 'package:namu/core/utils/sync_ids.dart';

void main() {
  const wallet = 'K7P29XQM4B8T';

  group('NAMU virtual book keys', () {
    test('encode/decode round-trips the wallet and secret', () {
      const secret = 'a strong secret/with+symbols';
      final key = BookKeyCodec.encode(
        walletId: 'K7P2-9XQM-4B8T',
        secret: secret,
      );
      expect(key.startsWith('NAMU1-$wallet-'), isTrue);

      final parts = BookKeyCodec.decode(key);
      expect(parts.walletId, wallet);
      expect(parts.formattedWalletId, 'K7P2-9XQM-4B8T');
      expect(parts.secret, secret);
      expect(BookKeyCodec.isValid(key), isTrue);
    });

    test('generated secrets are long, random and safe to paste', () {
      final a = BookKeyCodec.newSecret();
      final b = BookKeyCodec.newSecret();
      expect(a, isNot(b));
      expect(a.length, greaterThanOrEqualTo(40));
      expect(a, isNot(contains('-'))); // '-' is the key field separator
      expect(a, matches(RegExp(r'^[A-Za-z0-9+/]+$')));
      final key = BookKeyCodec.encode(walletId: wallet, secret: a);
      expect(BookKeyCodec.decode(key).secret, a);
    });

    test('rejects wallet-only text, wrong prefixes and damaged keys', () {
      expect(BookKeyCodec.isValid('K7P2-9XQM-4B8T'), isFalse);
      expect(BookKeyCodec.isValid('NAMU2-$wallet-YWJj'), isFalse);
      expect(BookKeyCodec.isValid('NAMU1-NOTAWALLET-YWJj'), isFalse);
      expect(
        () => BookKeyCodec.decode('NAMU1-$wallet-%%%'),
        throwsArgumentError,
      );
      expect(
        () => BookKeyCodec.encode(walletId: 'bad', secret: 'secret'),
        throwsArgumentError,
      );
    });

    test('tolerates whitespace from copied messages', () {
      final key = BookKeyCodec.encode(walletId: wallet, secret: 'secret1');
      final pasted = '  ${key.substring(0, 10)}\n${key.substring(10)}  ';
      expect(BookKeyCodec.decode(pasted).secret, 'secret1');
      expect(
        SyncIds.normalizeWalletId(
          BookKeyCodec.decode(pasted).formattedWalletId,
        ),
        wallet,
      );
    });
  });
}
