import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/utils/sync_ids.dart';

void main() {
  group('SyncIds.newSyncId', () {
    test('is a lowercase UUIDv4 and unique', () {
      final seen = <String>{};
      final pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      for (var i = 0; i < 200; i++) {
        final id = SyncIds.newSyncId();
        expect(id, matches(pattern));
        expect(seen.add(id), isTrue, reason: 'duplicate sync id: $id');
      }
    });
  });

  group('Wallet IDs', () {
    test('generated IDs are grouped, valid and unique', () {
      final seen = <String>{};
      for (var i = 0; i < 200; i++) {
        final wallet = SyncIds.newWalletId();
        expect(wallet, matches(r'^[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$'));
        expect(SyncIds.isValidWalletId(wallet), isTrue);
        expect(seen.add(SyncIds.normalizeWalletId(wallet)!), isTrue);
      }
    });

    test('normalization ignores dashes, spaces and case', () {
      expect(SyncIds.normalizeWalletId('k7p2-9xqm 4b8t'), 'K7P29XQM4B8T');
      expect(SyncIds.formatWalletId('K7P29XQM4B8T'), 'K7P2-9XQM-4B8T');
    });

    test('ambiguous or malformed IDs are rejected', () {
      expect(SyncIds.isValidWalletId('K7P2-9XQO-4B8T'), isFalse); // O
      expect(SyncIds.isValidWalletId('K7P2-9XQ0-4B8T'), isFalse); // 0
      expect(SyncIds.isValidWalletId('K7P2-9XQ1-4B8T'), isFalse); // 1
      expect(SyncIds.isValidWalletId('K7P2-9XQM'), isFalse); // too short
      expect(SyncIds.isValidWalletId(''), isFalse);
      expect(SyncIds.normalizeWalletId(null), isNull);
    });
  });
}
