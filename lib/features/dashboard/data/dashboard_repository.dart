import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/app_date.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/report_data.dart';
import '../../entities/data/entity_repository.dart';
import '../../reports/data/overdue_repository.dart';
import '../../transactions/data/transaction_repository.dart';

/// Computes every dashboard figure directly from SQLite.
class DashboardRepository {
  DashboardRepository(
    this._database,
    this._entities,
    this._transactions, [
    this._overdue,
  ]);

  final AppDatabase _database;
  final EntityRepository _entities;
  final TransactionRepository _transactions;
  final OverdueRepository? _overdue;

  Future<DashboardData> load({DateTime? now}) async {
    final db = await _database.database;
    final reference = AppDate.dateOnly(now ?? DateTime.now());

    final totalsRows = await db.rawQuery('''
      SELECT
        COALESCE(SUM(CASE WHEN transaction_type = 'send'
          THEN amount_paise ELSE 0 END), 0) AS sent_paise,
        COALESCE(SUM(CASE WHEN transaction_type = 'receive'
          THEN amount_paise ELSE 0 END), 0) AS received_paise,
        COUNT(*) AS transaction_count
      FROM transactions
      WHERE deleted_at IS NULL
    ''');
    final totals = totalsRows.first;
    final totalSent = (totals['sent_paise'] as num?)?.toInt() ?? 0;
    final totalReceived = (totals['received_paise'] as num?)?.toInt() ?? 0;
    final transactionCount =
        (totals['transaction_count'] as num?)?.toInt() ?? 0;

    final ledgers = await _entities.getLedgers(includeArchived: true);
    var toGet = 0;
    var toGive = 0;
    for (final ledger in ledgers) {
      if (ledger.outstandingPaise > 0) {
        toGet += ledger.outstandingPaise;
      } else if (ledger.outstandingPaise < 0) {
        toGive += -ledger.outstandingPaise;
      }
    }

    final counts = await _entities.activeCounts();
    final recent = await _transactions.recent(
      limit: AppConstants.recentTransactionCount,
    );

    final monthly = await _monthlySeries(db, reference);
    final activity = await _activitySeries(db, reference);
    final modes = await _paymentModes(db);
    final overdueRepository = _overdue;
    final overdue = overdueRepository == null
        ? null
        : await overdueRepository.summary(now: reference);

    final reminderRows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM reminders WHERE status = ?',
      [ReminderStatus.pending.name],
    );
    final pendingReminders = Sqflite.firstIntValue(reminderRows) ?? 0;

    return DashboardData(
      totalSentPaise: totalSent,
      totalReceivedPaise: totalReceived,
      totalToGetPaise: toGet,
      totalToGivePaise: toGive,
      peopleCount: counts[EntityType.person] ?? 0,
      businessCount: counts[EntityType.business] ?? 0,
      transactionCount: transactionCount,
      recentTransactions: recent,
      monthly: monthly,
      activity: activity,
      paymentModes: modes,
      pendingReminders: pendingReminders,
      totalRecoverableOutstandingPaise:
          overdue?.totalRecoverableOutstandingPaise ?? 0,
      totalPayableOutstandingPaise: overdue?.totalPayableOutstandingPaise ?? 0,
      totalOverduePaise: overdue?.receivableOverduePaise ?? 0,
      totalPayableOverduePaise: overdue?.payableOverduePaise ?? 0,
      overdueTransactionCount: overdue?.receivableOverdueTransactionCount ?? 0,
      payableOverdueTransactionCount:
          overdue?.payableOverdueTransactionCount ?? 0,
      overdueEntityCount: overdue?.receivableOverdueEntityCount ?? 0,
      payableOverdueEntityCount: overdue?.payableOverdueEntityCount ?? 0,
      upcomingDuePaise: overdue?.receivableUpcomingDuePaise ?? 0,
      payableUpcomingDuePaise: overdue?.payableUpcomingDuePaise ?? 0,
      overdueSummary: overdue,
    );
  }

  Future<List<MonthAmountPoint>> _monthlySeries(
    Database db,
    DateTime now,
  ) async {
    final months = AppDate.lastMonths(AppConstants.chartMonthCount, from: now);
    final start = months.first;
    final rows = await db.rawQuery(
      '''
      SELECT substr(transaction_date, 1, 7) AS ym,
             transaction_type,
             SUM(amount_paise) AS total
      FROM transactions
      WHERE transaction_date >= ? AND deleted_at IS NULL
      GROUP BY ym, transaction_type
    ''',
      [AppDate.isoDate(start)],
    );

    final sent = <String, int>{};
    final received = <String, int>{};
    for (final row in rows) {
      final key = row['ym'] as String?;
      if (key == null) continue;
      final total = (row['total'] as num?)?.toInt() ?? 0;
      if (row['transaction_type'] == TransactionType.send.name) {
        sent[key] = (sent[key] ?? 0) + total;
      } else {
        received[key] = (received[key] ?? 0) + total;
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

  Future<List<DayActivityPoint>> _activitySeries(
    Database db,
    DateTime now,
  ) async {
    final days = AppDate.lastDays(AppConstants.activityDayCount, from: now);
    final rows = await db.rawQuery(
      '''
      SELECT transaction_date AS d,
             COUNT(*) AS c,
             SUM(amount_paise) AS total
      FROM transactions
      WHERE transaction_date >= ? AND deleted_at IS NULL
      GROUP BY d
    ''',
      [AppDate.isoDate(days.first)],
    );
    final counts = <String, int>{};
    final amounts = <String, int>{};
    for (final row in rows) {
      final key = row['d'] as String?;
      if (key == null) continue;
      counts[key] = (row['c'] as num?)?.toInt() ?? 0;
      amounts[key] = (row['total'] as num?)?.toInt() ?? 0;
    }
    return days
        .map(
          (day) => DayActivityPoint(
            date: day,
            count: counts[AppDate.isoDate(day)] ?? 0,
            amountPaise: amounts[AppDate.isoDate(day)] ?? 0,
          ),
        )
        .toList();
  }

  Future<List<PaymentModeAmount>> _paymentModes(Database db) async {
    final rows = await db.rawQuery('''
      SELECT payment_mode, COUNT(*) AS c, SUM(amount_paise) AS total
      FROM transactions
      WHERE deleted_at IS NULL
      GROUP BY payment_mode
    ''');
    final result = rows.map((row) {
      final key = (row['payment_mode'] as String?) ?? PaymentMode.other.name;
      return PaymentModeAmount(
        modeKey: key,
        label: paymentModeLabelFromKey(key),
        count: (row['c'] as num?)?.toInt() ?? 0,
        amountPaise: (row['total'] as num?)?.toInt() ?? 0,
      );
    }).toList()..sort((a, b) => b.amountPaise.compareTo(a.amountPaise));
    return result;
  }
}
