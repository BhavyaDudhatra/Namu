import '../../../core/utils/app_date.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/report_data.dart';
import '../../entities/data/entity_repository.dart';
import '../../transactions/data/transaction_repository.dart';
import 'overdue_repository.dart';

/// Builds the complete report data set for a filter. Aggregation happens in
/// Dart from real transaction rows so every report shares the same source of
/// truth as the ledger balances.
class ReportRepository {
  ReportRepository(this._entities, this._transactions, [this._overdue]);

  final EntityRepository _entities;
  final TransactionRepository _transactions;
  final OverdueRepository? _overdue;

  Future<ReportData> build(ReportFilter filter, {DateTime? now}) async {
    final transactions = await _transactions.query(
      TransactionFilter(
        entityType: filter.entityType,
        dateFrom: filter.start,
        dateTo: filter.end,
        sort: TransactionSort.oldest,
      ),
    );
    final ledgers = await _entities.getLedgers(
      type: filter.entityType,
      includeArchived: true,
    );
    final overdueRepository = _overdue;
    final overdue = overdueRepository == null
        ? null
        : await overdueRepository.summary(now: now);

    return ReportData(
      filter: filter,
      generatedAt: DateTime.now(),
      transactions: transactions,
      entityLedgers: ledgers,
      daily: _groupByDay(transactions),
      weekly: _groupByWeek(transactions),
      monthly: _groupByMonth(transactions),
      yearly: _groupByYear(transactions),
      paymentModes: _paymentModes(transactions),
      entityStats: _entityStats(transactions, ledgers),
      monthlySendReceive: _monthlySeries(
        transactions,
        filter.start,
        filter.end,
      ),
      overdueSummary: overdue,
    );
  }

  List<ReportAggregate> _groupByDay(List<LedgerTransaction> transactions) {
    final buckets = <String, _Bucket>{};
    for (final transaction in transactions) {
      final key = AppDate.isoDate(transaction.date);
      buckets
          .putIfAbsent(
            key,
            () => _Bucket(
              label: AppDate.displayDate(transaction.date),
              start: transaction.date,
            ),
          )
          .add(transaction);
    }
    return _sorted(buckets.values);
  }

  List<ReportAggregate> _groupByWeek(List<LedgerTransaction> transactions) {
    final buckets = <String, _Bucket>{};
    for (final transaction in transactions) {
      final weekStart = AppDate.startOfWeek(transaction.date);
      final key = AppDate.isoDate(weekStart);
      buckets
          .putIfAbsent(
            key,
            () => _Bucket(
              label: 'Week of ${AppDate.displayDate(weekStart)}',
              start: weekStart,
            ),
          )
          .add(transaction);
    }
    return _sorted(buckets.values);
  }

  List<ReportAggregate> _groupByMonth(List<LedgerTransaction> transactions) {
    final buckets = <String, _Bucket>{};
    for (final transaction in transactions) {
      final month = AppDate.startOfMonth(transaction.date);
      final key = AppDate.monthKey(month);
      buckets
          .putIfAbsent(
            key,
            () => _Bucket(
              label: AppDate.displayMonthYear(month),
              start: month,
            ),
          )
          .add(transaction);
    }
    return _sorted(buckets.values);
  }

  List<ReportAggregate> _groupByYear(List<LedgerTransaction> transactions) {
    final buckets = <String, _Bucket>{};
    for (final transaction in transactions) {
      final year = AppDate.startOfYear(transaction.date);
      final key = year.year.toString();
      buckets
          .putIfAbsent(
            key,
            () => _Bucket(label: year.year.toString(), start: year),
          )
          .add(transaction);
    }
    return _sorted(buckets.values);
  }

  List<ReportAggregate> _sorted(Iterable<_Bucket> buckets) {
    final result = buckets.map((bucket) => bucket.toAggregate()).toList();
    result.sort((a, b) {
      final aStart = a.start ?? DateTime(2000);
      final bStart = b.start ?? DateTime(2000);
      return bStart.compareTo(aStart);
    });
    return result;
  }

  List<PaymentModeReportStats> _paymentModes(
    List<LedgerTransaction> transactions,
  ) {
    final sent = <PaymentMode, int>{};
    final received = <PaymentMode, int>{};
    final counts = <PaymentMode, int>{};
    for (final transaction in transactions) {
      counts[transaction.paymentMode] =
          (counts[transaction.paymentMode] ?? 0) + 1;
      if (transaction.isSend) {
        sent[transaction.paymentMode] =
            (sent[transaction.paymentMode] ?? 0) + transaction.amountPaise;
      } else {
        received[transaction.paymentMode] =
            (received[transaction.paymentMode] ?? 0) + transaction.amountPaise;
      }
    }
    final modes = <PaymentModeReportStats>[];
    for (final mode in PaymentMode.values) {
      if (!counts.containsKey(mode)) continue;
      modes.add(
        PaymentModeReportStats(
          mode: mode,
          count: counts[mode] ?? 0,
          sentPaise: sent[mode] ?? 0,
          receivedPaise: received[mode] ?? 0,
        ),
      );
    }
    modes.sort((a, b) => b.totalPaise.compareTo(a.totalPaise));
    return modes;
  }

  List<EntityPeriodStats> _entityStats(
    List<LedgerTransaction> transactions,
    List<EntityLedger> ledgers,
  ) {
    final sent = <int, int>{};
    final received = <int, int>{};
    final counts = <int, int>{};
    for (final transaction in transactions) {
      counts[transaction.entityId] =
          (counts[transaction.entityId] ?? 0) + 1;
      if (transaction.isSend) {
        sent[transaction.entityId] =
            (sent[transaction.entityId] ?? 0) + transaction.amountPaise;
      } else {
        received[transaction.entityId] =
            (received[transaction.entityId] ?? 0) + transaction.amountPaise;
      }
    }
    final result = ledgers.map((ledger) {
      final id = ledger.entity.id ?? -1;
      return EntityPeriodStats(
        entityId: id,
        entityName: ledger.entity.displayName,
        entityType: ledger.entity.type,
        sentPaise: sent[id] ?? 0,
        receivedPaise: received[id] ?? 0,
        count: counts[id] ?? 0,
        outstandingPaise: ledger.outstandingPaise,
        isArchived: ledger.entity.isArchived,
      );
    }).toList();
    result.sort((a, b) => b.volumePaise.compareTo(a.volumePaise));
    return result;
  }

  List<MonthAmountPoint> _monthlySeries(
    List<LedgerTransaction> transactions,
    DateTime start,
    DateTime end,
  ) {
    final endMonth = DateTime(end.year, end.month, 1);
    var startMonth = DateTime(start.year, start.month, 1);
    final months = <DateTime>[];
    final diff =
        (endMonth.year - startMonth.year) * 12 +
        (endMonth.month - startMonth.month);
    if (diff > 11) {
      startMonth = DateTime(endMonth.year, endMonth.month - 11, 1);
    }
    var cursor = startMonth;
    while (!cursor.isAfter(endMonth)) {
      months.add(cursor);
      cursor = DateTime(cursor.year, cursor.month + 1, 1);
    }
    final sent = <String, int>{};
    final received = <String, int>{};
    for (final transaction in transactions) {
      final key = AppDate.monthKey(transaction.date);
      if (transaction.isSend) {
        sent[key] = (sent[key] ?? 0) + transaction.amountPaise;
      } else {
        received[key] = (received[key] ?? 0) + transaction.amountPaise;
      }
    }
    return months
        .map(
          (month) => MonthAmountPoint(
            month: month,
            sentPaise: sent[AppDate.monthKey(month)] ?? 0,
            receivedPaise: received[AppDate.monthKey(month)] ?? 0,
          ),
        )
        .toList();
  }
}

class _Bucket {
  _Bucket({required this.label, required this.start});

  final String label;
  final DateTime start;
  int sentPaise = 0;
  int receivedPaise = 0;
  int count = 0;

  void add(LedgerTransaction transaction) {
    count++;
    if (transaction.isSend) {
      sentPaise += transaction.amountPaise;
    } else {
      receivedPaise += transaction.amountPaise;
    }
  }

  ReportAggregate toAggregate() {
    return ReportAggregate(
      label: label,
      start: start,
      sentPaise: sentPaise,
      receivedPaise: receivedPaise,
      count: count,
    );
  }
}
