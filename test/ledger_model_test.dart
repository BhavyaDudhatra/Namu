import 'package:flutter_test/flutter_test.dart';

import 'package:namu/core/utils/app_date.dart';
import 'package:namu/core/utils/money.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';

void main() {
  group('Money', () {
    test('formats INR with Indian digit grouping', () {
      expect(Money.format(10000000), contains('1,00,000.00'));
      expect(Money.format(10000000), contains('\u20B9'));
      expect(
        Money.format(-10000000, showSign: true),
        contains('-\u20B91,00,000.00'),
      );
      expect(Money.format(123456789, showSign: true), contains('12,34,567.89'));
      expect(Money.format(0), contains('0.00'));
    });

    test('parses rupee input into integer paise', () {
      expect(Money.parseToPaise('100000'), 10000000);
      expect(Money.parseToPaise('1,00,000.50'), 10000050);
      expect(Money.parseToPaise('0.99'), 99);
      expect(Money.parseToPaise('abc'), isNull);
      expect(Money.parseToPaise(''), isNull);
    });

    test('round-trips paise through the editable input format', () {
      expect(Money.toInput(123456), '1234.56');
      expect(Money.toInput(0), '0');
    });
  });

  group('Balance model', () {
    LedgerEntity entity({
      required int id,
      int opening = 0,
      OpeningBalanceType type = OpeningBalanceType.none,
    }) {
      final now = DateTime(2026, 1, 1);
      return LedgerEntity(
        id: id,
        type: EntityType.person,
        name: 'Rahul',
        openingBalancePaise: opening,
        openingBalanceType: type,
        createdAt: now,
        updatedAt: now,
      );
    }

    test('positive balance means the user has to get money', () {
      final ledger = EntityLedger(
        entity: entity(id: 1),
        totalSentPaise: 50000,
        recoverableSentPaise: 50000,
        totalReceivedPaise: 20000,
        transactionCount: 2,
      );
      expect(ledger.outstandingPaise, 30000);
      expect(ledger.status, BalanceStatus.toGet);
      expect(ledger.outstandingToGetPaise, 30000);
      expect(ledger.outstandingToGivePaise, 0);
    });

    test('negative balance means the user has to give money', () {
      final ledger = EntityLedger(
        entity: entity(id: 2),
        totalSentPaise: 10000,
        recoverableSentPaise: 10000,
        totalReceivedPaise: 60000,
        transactionCount: 2,
      );
      expect(ledger.outstandingPaise, -50000);
      expect(ledger.status, BalanceStatus.toGive);
      expect(ledger.outstandingToGetPaise, 0);
      expect(ledger.outstandingToGivePaise, 50000);
    });

    test('opening balance is applied exactly once', () {
      final toGet = EntityLedger(
        entity: entity(id: 3, opening: 150000, type: OpeningBalanceType.get),
        totalSentPaise: 25000,
        recoverableSentPaise: 25000,
        totalReceivedPaise: 10000,
        transactionCount: 2,
      );
      expect(toGet.outstandingPaise, 165000); // 1500 + 250 - 100

      final toGive = EntityLedger(
        entity: entity(id: 4, opening: 150000, type: OpeningBalanceType.give),
        totalSentPaise: 25000,
        recoverableSentPaise: 25000,
        totalReceivedPaise: 10000,
        transactionCount: 2,
      );
      expect(toGive.outstandingPaise, -135000); // -1500 + 250 - 100
    });

    test('equal send/receive settles the account', () {
      final ledger = EntityLedger(
        entity: entity(id: 5, opening: 10000, type: OpeningBalanceType.give),
        totalSentPaise: 20000,
        recoverableSentPaise: 20000,
        totalReceivedPaise: 10000,
        transactionCount: 2,
      );
      expect(ledger.outstandingPaise, 0);
      expect(ledger.status, BalanceStatus.settled);
    });

    test('net balance and recoverable due stay separate', () {
      final ledger = EntityLedger(
        entity: entity(id: 6),
        totalSentPaise: 50000,
        recoverableSentPaise: 30000,
        totalReceivedPaise: 20000,
        transactionCount: 4,
        allocatedRepaymentPaise: 10000,
      );
      expect(ledger.netBalancePaise, 10000); // 300 - 200
      expect(ledger.recoverableOutstandingPaise, 20000); // 300 - 100 linked
      expect(ledger.unallocatedReceivedPaise, 10000);
      expect(ledger.nonRecoverableSentPaise, 20000);
    });

    test('linking a repayment changes recoverable due but not net balance', () {
      final base = <String, Object?>{
        'totalSentPaise': 50000,
        'recoverableSentPaise': 50000,
        'totalReceivedPaise': 20000,
        'transactionCount': 3,
      };
      final unlinked = EntityLedger(
        entity: entity(id: 7),
        totalSentPaise: base['totalSentPaise'] as int,
        recoverableSentPaise: base['recoverableSentPaise'] as int,
        totalReceivedPaise: base['totalReceivedPaise'] as int,
        transactionCount: base['transactionCount'] as int,
      );
      final linked = EntityLedger(
        entity: entity(id: 7),
        totalSentPaise: base['totalSentPaise'] as int,
        recoverableSentPaise: base['recoverableSentPaise'] as int,
        totalReceivedPaise: base['totalReceivedPaise'] as int,
        transactionCount: base['transactionCount'] as int,
        allocatedRepaymentPaise: 20000,
      );
      expect(linked.netBalancePaise, unlinked.netBalancePaise);
      expect(linked.recoverableOutstandingPaise, 30000);
      expect(unlinked.recoverableOutstandingPaise, 50000);
      expect(linked.unallocatedReceivedPaise, 0);
      expect(unlinked.unallocatedReceivedPaise, 20000);
    });
  });

  group('Report aggregation', () {
    test('date helpers resolve to real ranges', () {
      final now = DateTime(2026, 5, 15, 12);
      final monthStart = DateTime(now.year, now.month, 1);
      final monthEnd = DateTime(now.year, now.month + 1, 0);
      expect(AppDate.isoDate(monthStart), '2026-05-01');
      expect(AppDate.isoDate(monthEnd), '2026-05-31');
    });
  });
}
