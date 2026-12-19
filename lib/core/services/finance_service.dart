import 'dart:math' as math;

import '../../core/utils/app_date.dart';
import '../../shared/models/enums.dart';
import '../../shared/models/overdue.dart';

/// Single source of truth for NAMU's money arithmetic.
///
/// All values are integer paise. The app deliberately keeps three different
/// figures separate:
///
/// * **Net balance** — `signed opening + recoverable sends - all receives +
///   payable repayments linked from sends`. This is the current position with
///   an entity and answers "who owes whom?" on the ledger.
/// * **Receivable outstanding** — recoverable sends minus receives explicitly
///   linked to them. A receive does not silently reduce this figure.
/// * **Payable outstanding** — repayable receives (borrowed money) minus sends
///   explicitly linked as repayments. A non-repayable receive is never payable.
/// * **Non-recoverable expense** — sends marked as gifts/expenses. They are
///   part of money-out history, but never counted as receivable.
///
/// Overdue, aging and credit-limit figures also live here so widgets and
/// repositories can never use a subtly different formula.
class FinanceService {
  const FinanceService._();

  static const instance = FinanceService._();

  int netBalancePaise({
    required int signedOpeningBalancePaise,
    required int recoverableSentPaise,
    required int totalReceivedPaise,
    int allocatedPayableRepaymentPaise = 0,
  }) {
    return signedOpeningBalancePaise +
        recoverableSentPaise -
        totalReceivedPaise +
        allocatedPayableRepaymentPaise;
  }

  int recoverableOutstandingPaise({
    required int signedOpeningBalancePaise,
    required int recoverableSentPaise,
    required int allocatedRepaymentPaise,
  }) {
    return signedOpeningBalancePaise +
        recoverableSentPaise -
        allocatedRepaymentPaise;
  }

  int unallocatedReceivedPaise({
    required int totalReceivedPaise,
    required int allocatedRepaymentPaise,
    int repayableReceivedPaise = 0,
  }) {
    final value =
        totalReceivedPaise - repayableReceivedPaise - allocatedRepaymentPaise;
    return value > 0 ? value : 0;
  }

  int nonRecoverableExpensePaise({
    required int totalSentPaise,
    required int recoverableSentPaise,
  }) {
    final value = totalSentPaise - recoverableSentPaise;
    return value > 0 ? value : 0;
  }

  /// Explicit receivable principal still owed back, excluding opening balance.
  int recoverablePrincipalOutstandingPaise({
    required int recoverableSentPaise,
    required int allocatedRepaymentPaise,
  }) => remainingPaise(
    originalPaise: recoverableSentPaise,
    allocatedPaise: allocatedRepaymentPaise,
  );

  /// Explicit payable principal still to repay: borrowed receives minus sent
  /// repayments linked to them. Ordinary (non-repayable) receives never enter.
  int payableOutstandingPaise({
    required int repayableReceivedPaise,
    required int allocatedPayableRepaymentPaise,
  }) => remainingPaise(
    originalPaise: repayableReceivedPaise,
    allocatedPaise: allocatedPayableRepaymentPaise,
  );

  int nonRepayableReceivedPaise({
    required int totalReceivedPaise,
    required int repayableReceivedPaise,
  }) {
    final value = totalReceivedPaise - repayableReceivedPaise;
    return value > 0 ? value : 0;
  }

  /// Sent money not already used as a payable repayment and not lent as a
  /// recoverable principal. Only this portion can settle borrowed money.
  int unallocatedRepaymentSentPaise({
    required int totalSentPaise,
    required int recoverableSentPaise,
    required int allocatedPayableRepaymentPaise,
  }) {
    final value =
        totalSentPaise - recoverableSentPaise - allocatedPayableRepaymentPaise;
    return value > 0 ? value : 0;
  }

  /// Signed explicit obligation position including opening balance:
  /// positive means money still to get back, negative means money still to
  /// repay. This is separate from ordinary sent/received totals.
  int netObligationPaise({
    required int signedOpeningBalancePaise,
    required int recoverableSentPaise,
    required int allocatedRepaymentPaise,
    required int repayableReceivedPaise,
    required int allocatedPayableRepaymentPaise,
  }) {
    return signedOpeningBalancePaise +
        recoverableSentPaise -
        allocatedRepaymentPaise -
        repayableReceivedPaise +
        allocatedPayableRepaymentPaise;
  }

  /// Currencies NAMU can record. INR is the canonical/default currency:
  /// every stored `amount_paise` is INR paise.
  static const List<String> supportedCurrencies = [
    'INR',
    'USD',
    'EUR',
    'GBP',
    'AED',
    'JPY',
    'AUD',
    'CAD',
    'SGD',
  ];

  /// Minor-unit exponent per currency (digits after the decimal point).
  static const Map<String, int> currencyExponents = {
    'INR': 2,
    'USD': 2,
    'EUR': 2,
    'GBP': 2,
    'AED': 2,
    'JPY': 0,
    'AUD': 2,
    'CAD': 2,
    'SGD': 2,
  };

  static int minorUnitExponent(String code) =>
      currencyExponents[code.toUpperCase()] ?? 2;

  /// Converts a foreign minor amount to canonical INR paise.
  ///
  /// [rateMicro] is INR paise per one foreign minor unit, scaled by 1e6
  /// (e.g. USD at ₹83.25 ⇒ 83.25 paise per cent ⇒ 83250000). Rounds half-up.
  int convertToInrPaise({
    required int foreignMinorAmount,
    required int rateMicro,
  }) {
    if (foreignMinorAmount <= 0 || rateMicro <= 0) return 0;
    return (foreignMinorAmount * rateMicro + 500000) ~/ 1000000;
  }

  /// Converts a major-unit amount (e.g. dollars) into minor units.
  int toMinorUnits(double majorAmount, String code) {
    return (majorAmount * math.pow(10, minorUnitExponent(code))).round();
  }

  /// Transaction-level remaining amount. Repayments are linked explicitly;
  /// the result is clamped so stale/over-allocated data cannot show a negative
  /// receivable.
  int remainingPaise({
    required int originalPaise,
    required int allocatedPaise,
  }) {
    final value = originalPaise - allocatedPaise;
    return value > 0 ? value : 0;
  }

  /// Calendar days from [date] to [now]. A date in the future yields zero for
  /// overdue purposes. `AppDate.daysBetween` compares date-only UTC values so
  /// DST cannot introduce an off-by-one error.
  int daysPast({required DateTime? date, required DateTime now}) {
    if (date == null) return 0;
    final days = AppDate.daysBetween(date, now);
    return days > 0 ? days : 0;
  }

  /// `due_date` is primary; `expected_return_date` is used only when due_date
  /// is missing. This matches the existing recoverable-send form semantics.
  DateTime? effectiveDueDate({
    required DateTime? dueDate,
    required DateTime? expectedReturnDate,
  }) => dueDate ?? expectedReturnDate;

  AgingBucket agingBucket({
    required DateTime? dueDate,
    DateTime? expectedReturnDate,
    required DateTime now,
  }) {
    final days = daysPast(
      date: effectiveDueDate(
        dueDate: dueDate,
        expectedReturnDate: expectedReturnDate,
      ),
      now: now,
    );
    if (days <= 0) return AgingBucket.notDue;
    if (days <= 30) return AgingBucket.overdue0To30;
    if (days <= 60) return AgingBucket.overdue31To60;
    return AgingBucket.overdue61Plus;
  }

  RecoverableDueStatus dueStatus({
    required DateTime? dueDate,
    DateTime? expectedReturnDate,
    required DateTime now,
  }) {
    final effective = effectiveDueDate(
      dueDate: dueDate,
      expectedReturnDate: expectedReturnDate,
    );
    if (effective == null) return RecoverableDueStatus.noDueDate;
    final days = daysPast(date: effective, now: now);
    return days > 0
        ? RecoverableDueStatus.overdue
        : RecoverableDueStatus.upcoming;
  }

  /// Credit limits apply to recoverable outstanding only. Negative exposure
  /// (for example a "give" opening balance) consumes no limit.
  CreditLimitStatus creditLimitStatus({
    required int outstandingPaise,
    required int? creditLimitPaise,
  }) {
    final limit = creditLimitPaise;
    if (limit == null || limit <= 0) {
      return CreditLimitStatus(
        creditLimitPaise: null,
        outstandingPaise: outstandingPaise,
        availablePaise: 0,
        exceededPaise: 0,
      );
    }
    final used = outstandingPaise > 0 ? outstandingPaise : 0;
    final available = limit - used;
    return CreditLimitStatus(
      creditLimitPaise: limit,
      outstandingPaise: used,
      availablePaise: available > 0 ? available : 0,
      exceededPaise: available < 0 ? -available : 0,
    );
  }

  AgingSummary agingSummary(List<RecoverableExposure> exposures) {
    var notDuePaise = 0;
    var overdue0To30Paise = 0;
    var overdue31To60Paise = 0;
    var overdue61PlusPaise = 0;
    var notDueCount = 0;
    var overdue0To30Count = 0;
    var overdue31To60Count = 0;
    var overdue61PlusCount = 0;

    for (final item in exposures) {
      switch (item.agingBucket) {
        case AgingBucket.notDue:
          notDuePaise += item.outstandingPaise;
          notDueCount++;
        case AgingBucket.overdue0To30:
          overdue0To30Paise += item.outstandingPaise;
          overdue0To30Count++;
        case AgingBucket.overdue31To60:
          overdue31To60Paise += item.outstandingPaise;
          overdue31To60Count++;
        case AgingBucket.overdue61Plus:
          overdue61PlusPaise += item.outstandingPaise;
          overdue61PlusCount++;
      }
    }

    return AgingSummary(
      notDuePaise: notDuePaise,
      overdue0To30Paise: overdue0To30Paise,
      overdue31To60Paise: overdue31To60Paise,
      overdue61PlusPaise: overdue61PlusPaise,
      notDueCount: notDueCount,
      overdue0To30Count: overdue0To30Count,
      overdue31To60Count: overdue31To60Count,
      overdue61PlusCount: overdue61PlusCount,
    );
  }

  List<EntityOverdueSummary> entityOverdueSummaries(
    List<RecoverableExposure> exposures, {
    Map<int, int?> creditLimits = const {},
  }) {
    final grouped = <int, List<RecoverableExposure>>{};
    for (final item in exposures) {
      grouped
          .putIfAbsent(item.entityId, () => <RecoverableExposure>[])
          .add(item);
    }
    final result = grouped.entries.map((entry) {
      final items = entry.value;
      final receivableItems = items.where((item) => item.isReceivable).toList();
      final total = agingSummary(receivableItems).totalPaise;
      return EntityOverdueSummary(
        entityId: entry.key,
        entityName: items.first.entityName,
        entityType: items.first.entityType,
        exposures: items,
        aging: agingSummary(items),
        creditLimitStatus: creditLimitStatus(
          outstandingPaise: total,
          creditLimitPaise: creditLimits[entry.key],
        ),
      );
    }).toList()..sort((a, b) => b.overduePaise.compareTo(a.overduePaise));
    return result;
  }

  OverdueSummary overdueSummary({
    required DateTime today,
    required List<RecoverableExposure> exposures,
    Map<int, int?> creditLimits = const {},
  }) {
    return OverdueSummary(
      today: today,
      exposures: exposures,
      aging: agingSummary(exposures),
      entities: entityOverdueSummaries(exposures, creditLimits: creditLimits),
    );
  }

  BalanceStatus statusFrom(int signedPaise) =>
      balanceStatusFromSignedPaise(signedPaise);
}
