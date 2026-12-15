import '../../../core/database/app_database.dart';
import '../../../core/services/finance_service.dart';
import '../../../core/utils/app_date.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../../shared/models/overdue.dart';
import '../../transactions/data/settlement_repository.dart';

/// Builds allocation-aware obligation exposure, overdue and aging data.
///
/// Receivable exposures are recoverable SEND rows; payable exposures are
/// repayable RECEIVE rows (borrowed money). Repayments come only from explicit
/// settlement allocations, so unlinked money never reduces an obligation.
class OverdueRepository {
  OverdueRepository(this._database, this._settlement);

  final AppDatabase _database;
  final SettlementRepository _settlement;
  final FinanceService _finance = FinanceService.instance;

  /// Receivable exposures only (kept for backward-compatible callers/tests).
  Future<List<RecoverableExposure>> exposures({int? entityId, DateTime? now}) =>
      _load(
        entityId: entityId,
        now: now,
        direction: ObligationDirection.receivable,
      );

  /// Payable exposures only: repayable receives still to be repaid.
  Future<List<RecoverableExposure>> payableExposures({
    int? entityId,
    DateTime? now,
  }) => _load(
    entityId: entityId,
    now: now,
    direction: ObligationDirection.payable,
  );

  /// Both directions, oldest transaction first.
  Future<List<RecoverableExposure>> allExposures({
    int? entityId,
    DateTime? now,
  }) async {
    final reference = AppDate.dateOnly(now ?? DateTime.now());
    final receivables = await exposures(entityId: entityId, now: reference);
    final payables = await payableExposures(entityId: entityId, now: reference);
    final result = [...receivables, ...payables]
      ..sort((a, b) {
        final byDate = a.transactionDate.compareTo(b.transactionDate);
        return byDate != 0 ? byDate : a.id.compareTo(b.id);
      });
    return result;
  }

  Future<List<RecoverableExposure>> _load({
    required ObligationDirection direction,
    int? entityId,
    DateTime? now,
  }) async {
    final db = await _database.database;
    final where = direction == ObligationDirection.receivable
        ? <String>[
            "t.transaction_type = 'send'",
            't.is_recoverable = 1',
            't.deleted_at IS NULL',
          ]
        : <String>[
            "t.transaction_type = 'receive'",
            't.is_repayable = 1',
            't.deleted_at IS NULL',
          ];
    final args = <Object?>[];
    if (entityId != null) {
      where.add('t.entity_id = ?');
      args.add(entityId);
    }
    final rows = await db.rawQuery('''
      SELECT t.*, e.name AS entity_name, e.type AS entity_type
      FROM transactions t
      JOIN entities e ON e.id = t.entity_id
      WHERE ${where.join(' AND ')}
      ORDER BY t.transaction_date ASC, t.transaction_time ASC, t.id ASC
    ''', args);

    final reference = AppDate.dateOnly(now ?? DateTime.now());
    final result = <RecoverableExposure>[];
    for (final row in rows) {
      final tx = LedgerTransaction.fromJoinedMap(row);
      if (direction == ObligationDirection.receivable) {
        if (!tx.isReceivablePrincipal) continue;
      } else if (!tx.isPayablePrincipal) {
        continue;
      }
      final allocated = direction == ObligationDirection.receivable
          ? await _settlement.allocatedToRecoverable(tx.id)
          : await _settlement.allocatedToPayable(tx.id);
      final outstanding = _finance.remainingPaise(
        originalPaise: tx.amountPaise,
        allocatedPaise: allocated,
      );
      if (outstanding <= 0) continue;

      final effective = _finance.effectiveDueDate(
        dueDate: tx.dueDate,
        expectedReturnDate: tx.expectedReturnDate,
      );
      result.add(
        RecoverableExposure(
          id: tx.id,
          entityId: tx.entityId,
          entityName: tx.entityName,
          entityType: tx.entityType,
          transactionDate: tx.date,
          originalPaise: tx.amountPaise,
          allocatedPaise: allocated,
          outstandingPaise: outstanding,
          dueDate: tx.dueDate,
          expectedReturnDate: tx.expectedReturnDate,
          effectiveDueDate: effective,
          daysOverdue: _finance.daysPast(date: effective, now: reference),
          daysPastExpectedReturn: _finance.daysPast(
            date: tx.expectedReturnDate,
            now: reference,
          ),
          agingBucket: _finance.agingBucket(
            dueDate: tx.dueDate,
            expectedReturnDate: tx.expectedReturnDate,
            now: reference,
          ),
          dueStatus: _finance.dueStatus(
            dueDate: tx.dueDate,
            expectedReturnDate: tx.expectedReturnDate,
            now: reference,
          ),
          direction: direction,
        ),
      );
    }
    return result;
  }

  Future<Map<int, int?>> _creditLimits({int? entityId}) async {
    final db = await _database.database;
    final rows = entityId == null
        ? await db.query('entities', columns: ['id', 'credit_limit_paise'])
        : await db.query(
            'entities',
            columns: ['id', 'credit_limit_paise'],
            where: 'id = ?',
            whereArgs: [entityId],
          );
    return {
      for (final row in rows)
        (row['id'] as num).toInt(): (row['credit_limit_paise'] as num?)
            ?.toInt(),
    };
  }

  Future<OverdueSummary> summary({int? entityId, DateTime? now}) async {
    final reference = AppDate.dateOnly(now ?? DateTime.now());
    final items = await allExposures(entityId: entityId, now: reference);
    final limits = await _creditLimits(entityId: entityId);
    return _finance.overdueSummary(
      today: reference,
      exposures: items,
      creditLimits: limits,
    );
  }

  Future<OverdueReport> build({
    OverdueFilter filter = const OverdueFilter(),
    DateTime? now,
  }) async {
    final reference = AppDate.dateOnly(now ?? DateTime.now());
    final items = await allExposures(entityId: filter.entityId, now: reference);
    final limits = await _creditLimits(entityId: filter.entityId);
    final summary = _finance.overdueSummary(
      today: reference,
      exposures: items,
      creditLimits: limits,
    );
    final transactions = _applyFilter(items, filter);
    return OverdueReport(
      filter: filter,
      summary: summary,
      transactions: transactions,
    );
  }

  List<RecoverableExposure> _applyFilter(
    List<RecoverableExposure> items,
    OverdueFilter filter,
  ) {
    final from = filter.dateFrom == null
        ? null
        : AppDate.dateOnly(filter.dateFrom!);
    final to = filter.dateTo == null ? null : AppDate.dateOnly(filter.dateTo!);

    final filtered = items.where((item) {
      if (filter.direction != null && item.direction != filter.direction) {
        return false;
      }
      if (filter.entityType != null && item.entityType != filter.entityType) {
        return false;
      }
      if (filter.entityId != null && item.entityId != filter.entityId) {
        return false;
      }
      if (filter.agingBucket != null &&
          item.agingBucket != filter.agingBucket) {
        return false;
      }
      if (!_matchesDueFilter(item, filter.dueFilter)) return false;
      if (filter.minOutstandingPaise != null &&
          item.outstandingPaise < filter.minOutstandingPaise!) {
        return false;
      }
      if (filter.maxOutstandingPaise != null &&
          item.outstandingPaise > filter.maxOutstandingPaise!) {
        return false;
      }
      if (from != null || to != null) {
        final date = item.effectiveDueDate;
        if (date == null) return false;
        final value = AppDate.dateOnly(date);
        if (from != null && value.isBefore(from)) return false;
        if (to != null && value.isAfter(to)) return false;
      }
      return true;
    }).toList();

    filtered.sort(
      (a, b) => switch (filter.sort) {
        OverdueSort.oldestOverdue => _oldestOverdueCompare(a, b),
        OverdueSort.highestOutstanding => _highestOutstandingCompare(a, b),
        OverdueSort.entityName => _entityNameCompare(a, b),
        OverdueSort.dueDate => _dueDateCompare(a, b),
      },
    );
    return filtered;
  }

  bool _matchesDueFilter(RecoverableExposure item, OverdueDueFilter filter) {
    return switch (filter) {
      OverdueDueFilter.all => true,
      OverdueDueFilter.overdue => item.isOverdue,
      OverdueDueFilter.upcoming => item.isUpcoming,
      OverdueDueFilter.noDueDate =>
        item.dueStatus == RecoverableDueStatus.noDueDate,
    };
  }

  int _oldestOverdueCompare(RecoverableExposure a, RecoverableExposure b) {
    final overdueFirst = (b.isOverdue ? 1 : 0) - (a.isOverdue ? 1 : 0);
    if (overdueFirst != 0) return overdueFirst;
    final days = b.daysOverdue.compareTo(a.daysOverdue);
    if (days != 0) return days;
    return a.transactionDate.compareTo(b.transactionDate);
  }

  int _highestOutstandingCompare(RecoverableExposure a, RecoverableExposure b) {
    final amount = b.outstandingPaise.compareTo(a.outstandingPaise);
    if (amount != 0) return amount;
    return b.daysOverdue.compareTo(a.daysOverdue);
  }

  int _entityNameCompare(RecoverableExposure a, RecoverableExposure b) {
    final name = a.entityName.toLowerCase().compareTo(
      b.entityName.toLowerCase(),
    );
    if (name != 0) return name;
    return b.outstandingPaise.compareTo(a.outstandingPaise);
  }

  int _dueDateCompare(RecoverableExposure a, RecoverableExposure b) {
    final aDate = a.effectiveDueDate ?? DateTime(9999);
    final bDate = b.effectiveDueDate ?? DateTime(9999);
    final date = aDate.compareTo(bDate);
    if (date != 0) return date;
    return b.outstandingPaise.compareTo(a.outstandingPaise);
  }
}
