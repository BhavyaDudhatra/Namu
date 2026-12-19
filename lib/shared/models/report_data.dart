import 'ledger_entity.dart';
import 'ledger_transaction.dart';
import 'enums.dart';
import 'filters.dart';
import 'overdue.dart';

class MonthAmountPoint {
  const MonthAmountPoint({
    required this.month,
    required this.sentPaise,
    required this.receivedPaise,
  });

  final DateTime month;
  final int sentPaise;
  final int receivedPaise;

  int get totalPaise => sentPaise + receivedPaise;
}

class DayActivityPoint {
  const DayActivityPoint({
    required this.date,
    required this.count,
    required this.amountPaise,
  });

  final DateTime date;
  final int count;
  final int amountPaise;
}

class PaymentModeAmount {
  const PaymentModeAmount({
    required this.modeKey,
    required this.label,
    required this.count,
    required this.amountPaise,
  });

  final String modeKey;
  final String label;
  final int count;
  final int amountPaise;
}

/// Everything the dashboard needs, computed from the database in one pass.
class DashboardData {
  const DashboardData({
    required this.totalSentPaise,
    required this.totalReceivedPaise,
    required this.totalToGetPaise,
    required this.totalToGivePaise,
    required this.peopleCount,
    required this.businessCount,
    required this.transactionCount,
    required this.recentTransactions,
    required this.monthly,
    required this.activity,
    required this.paymentModes,
    required this.pendingReminders,
    this.totalRecoverableOutstandingPaise = 0,
    this.totalPayableOutstandingPaise = 0,
    this.totalOverduePaise = 0,
    this.totalPayableOverduePaise = 0,
    this.overdueTransactionCount = 0,
    this.payableOverdueTransactionCount = 0,
    this.overdueEntityCount = 0,
    this.payableOverdueEntityCount = 0,
    this.upcomingDuePaise = 0,
    this.payableUpcomingDuePaise = 0,
    this.overdueSummary,
  });

  final int totalSentPaise;
  final int totalReceivedPaise;
  final int totalToGetPaise;
  final int totalToGivePaise;
  final int peopleCount;
  final int businessCount;
  final int transactionCount;
  final List<LedgerTransaction> recentTransactions;
  final List<MonthAmountPoint> monthly;
  final List<DayActivityPoint> activity;
  final List<PaymentModeAmount> paymentModes;
  final int pendingReminders;

  /// Allocation-aware receivable figures for the Home overdue section.
  /// `totalOverduePaise`, counts and `upcomingDuePaise` remain receivable-only
  /// for backward compatibility; payable equivalents are named explicitly.
  final int totalRecoverableOutstandingPaise;
  final int totalPayableOutstandingPaise;
  final int totalOverduePaise;
  final int totalPayableOverduePaise;
  final int overdueTransactionCount;
  final int payableOverdueTransactionCount;
  final int overdueEntityCount;
  final int payableOverdueEntityCount;
  final int upcomingDuePaise;
  final int payableUpcomingDuePaise;
  final OverdueSummary? overdueSummary;

  int get netOutstandingPaise => totalToGetPaise - totalToGivePaise;

  int get entityCount => peopleCount + businessCount;

  int get totalVolumePaise => totalSentPaise + totalReceivedPaise;

  PaymentModeAmount? get topPaymentMode {
    if (paymentModes.isEmpty) return null;
    return paymentModes.reduce(
      (a, b) => a.amountPaise >= b.amountPaise ? a : b,
    );
  }
}

/// Aggregated totals for a labelled period / bucket.
class ReportAggregate {
  const ReportAggregate({
    required this.label,
    this.start,
    this.sentPaise = 0,
    this.receivedPaise = 0,
    this.count = 0,
  });

  final String label;
  final DateTime? start;
  final int sentPaise;
  final int receivedPaise;
  final int count;

  int get netPaise => sentPaise - receivedPaise;

  int get volumePaise => sentPaise + receivedPaise;

  ReportAggregate add({
    int sent = 0,
    int received = 0,
    int transactionCount = 0,
  }) {
    return ReportAggregate(
      label: label,
      start: start,
      sentPaise: sentPaise + sent,
      receivedPaise: receivedPaise + received,
      count: count + transactionCount,
    );
  }
}

class EntityPeriodStats {
  const EntityPeriodStats({
    required this.entityId,
    required this.entityName,
    required this.entityType,
    required this.sentPaise,
    required this.receivedPaise,
    required this.count,
    required this.outstandingPaise,
    required this.isArchived,
  });

  final int entityId;
  final String entityName;
  final EntityType entityType;
  final int sentPaise;
  final int receivedPaise;
  final int count;
  final int outstandingPaise;
  final bool isArchived;

  int get volumePaise => sentPaise + receivedPaise;
}

class PaymentModeReportStats {
  const PaymentModeReportStats({
    required this.modeKey,
    required this.label,
    required this.count,
    required this.sentPaise,
    required this.receivedPaise,
  });

  final String modeKey;
  final String label;
  final int count;
  final int sentPaise;
  final int receivedPaise;

  int get totalPaise => sentPaise + receivedPaise;
}

/// Full data set backing the Reports screen, its drill-downs and exports.
class ReportData {
  const ReportData({
    required this.filter,
    required this.generatedAt,
    required this.transactions,
    required this.entityLedgers,
    required this.daily,
    required this.weekly,
    required this.monthly,
    required this.yearly,
    required this.paymentModes,
    required this.entityStats,
    required this.monthlySendReceive,
    this.overdueSummary,
  });

  final ReportFilter filter;
  final DateTime generatedAt;
  final List<LedgerTransaction> transactions;
  final List<EntityLedger> entityLedgers;
  final List<ReportAggregate> daily;
  final List<ReportAggregate> weekly;
  final List<ReportAggregate> monthly;
  final List<ReportAggregate> yearly;
  final List<PaymentModeReportStats> paymentModes;
  final List<EntityPeriodStats> entityStats;
  final List<MonthAmountPoint> monthlySendReceive;
  final OverdueSummary? overdueSummary;

  int get totalSentPaise => transactions
      .where((t) => t.isSend)
      .fold(0, (sum, t) => sum + t.amountPaise);

  int get totalReceivedPaise => transactions
      .where((t) => !t.isSend)
      .fold(0, (sum, t) => sum + t.amountPaise);

  int get transactionCount => transactions.length;

  int get netPeriodPaise => totalSentPaise - totalReceivedPaise;

  /// Cashflow from the user's perspective for this period: received − sent.
  int get cashflowNetPaise => totalReceivedPaise - totalSentPaise;

  int get sentCount => transactions.where((t) => t.isSend).length;
  int get receivedCount => transactions.where((t) => !t.isSend).length;

  /// Month with the strongest net inflow (received − sent) in the series.
  MonthAmountPoint? get bestCashflowMonth {
    if (monthlySendReceive.isEmpty) return null;
    return monthlySendReceive.reduce(
      (a, b) =>
          (b.receivedPaise - b.sentPaise) > (a.receivedPaise - a.sentPaise)
          ? b
          : a,
    );
  }

  /// Month with the weakest net inflow (largest net outflow) in the series.
  MonthAmountPoint? get worstCashflowMonth {
    if (monthlySendReceive.isEmpty) return null;
    return monthlySendReceive.reduce(
      (a, b) =>
          (b.receivedPaise - b.sentPaise) < (a.receivedPaise - a.sentPaise)
          ? b
          : a,
    );
  }

  /// Average monthly net cashflow across the series (zero months included).
  int get averageMonthlyNetPaise {
    if (monthlySendReceive.isEmpty) return 0;
    final total = monthlySendReceive.fold<int>(
      0,
      (sum, point) => sum + point.receivedPaise - point.sentPaise,
    );
    return total ~/ monthlySendReceive.length;
  }

  LedgerTransaction? get largestTransaction {
    if (transactions.isEmpty) return null;
    return transactions.reduce((a, b) => b.amountPaise > a.amountPaise ? b : a);
  }

  LedgerTransaction? get largestSend {
    final sends = transactions.where((t) => t.isSend).toList();
    if (sends.isEmpty) return null;
    return sends.reduce((a, b) => b.amountPaise > a.amountPaise ? b : a);
  }

  LedgerTransaction? get largestReceive {
    final receives = transactions.where((t) => !t.isSend).toList();
    if (receives.isEmpty) return null;
    return receives.reduce((a, b) => b.amountPaise > a.amountPaise ? b : a);
  }

  double get averageTransactionPaise => transactions.isEmpty
      ? 0
      : transactions.fold<int>(0, (sum, t) => sum + t.amountPaise) /
            transactions.length;

  /// Entities with lent money still to get back (allocation-aware principal).
  List<EntityLedger> get receivables =>
      entityLedgers
          .where((e) => e.recoverablePrincipalOutstandingPaise > 0)
          .toList()
        ..sort(
          (a, b) => b.recoverablePrincipalOutstandingPaise.compareTo(
            a.recoverablePrincipalOutstandingPaise,
          ),
        );

  /// Entities with borrowed money still to repay (allocation-aware principal).
  List<EntityLedger> get payables =>
      entityLedgers.where((e) => e.payableOutstandingPaise > 0).toList()..sort(
        (a, b) =>
            b.payableOutstandingPaise.compareTo(a.payableOutstandingPaise),
      );

  List<EntityLedger> get settled =>
      entityLedgers.where((e) => e.outstandingPaise == 0).toList();

  int get totalReceivablesPaise => receivables.fold<int>(
    0,
    (sum, e) => sum + e.recoverablePrincipalOutstandingPaise,
  );

  int get totalPayablesPaise =>
      payables.fold<int>(0, (sum, e) => sum + e.payableOutstandingPaise);

  EntityPeriodStats? get topEntity {
    if (entityStats.isEmpty) return null;
    return entityStats.reduce((a, b) => a.volumePaise >= b.volumePaise ? a : b);
  }
}
