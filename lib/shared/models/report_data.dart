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
    this.totalOverduePaise = 0,
    this.overdueTransactionCount = 0,
    this.overdueEntityCount = 0,
    this.upcomingDuePaise = 0,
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

  /// Allocation-aware recoverable figures for the Home overdue section.
  final int totalRecoverableOutstandingPaise;
  final int totalOverduePaise;
  final int overdueTransactionCount;
  final int overdueEntityCount;
  final int upcomingDuePaise;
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

  double get averageTransactionPaise => transactions.isEmpty
      ? 0
      : transactions.fold<int>(0, (sum, t) => sum + t.amountPaise) /
            transactions.length;

  List<EntityLedger> get receivables =>
      entityLedgers.where((e) => e.outstandingPaise > 0).toList()
        ..sort((a, b) => b.outstandingPaise.compareTo(a.outstandingPaise));

  List<EntityLedger> get payables =>
      entityLedgers.where((e) => e.outstandingPaise < 0).toList()
        ..sort((a, b) => a.outstandingPaise.compareTo(b.outstandingPaise));

  List<EntityLedger> get settled =>
      entityLedgers.where((e) => e.outstandingPaise == 0).toList();

  int get totalReceivablesPaise =>
      receivables.fold(0, (sum, e) => sum + e.outstandingPaise);

  int get totalPayablesPaise =>
      payables.fold(0, (sum, e) => sum - e.outstandingPaise);

  EntityPeriodStats? get topEntity {
    if (entityStats.isEmpty) return null;
    return entityStats.reduce((a, b) => a.volumePaise >= b.volumePaise ? a : b);
  }
}
