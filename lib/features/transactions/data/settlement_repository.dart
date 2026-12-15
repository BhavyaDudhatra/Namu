import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/payable_allocation.dart';
import '../../../shared/models/receivable_allocation.dart';
import '../../../shared/models/settlement_summary.dart';
import '../../activity/data/activity_log_repository.dart';

class SettlementException implements Exception {
  SettlementException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Manages partial-repayment allocations in both directions:
///
/// * Receivable: a non-repayable RECEIVE settles a recoverable SEND.
/// * Payable: a non-recoverable SEND settles a repayable RECEIVE.
///
/// Rules (enforced here):
/// - The principal must be an explicit obligation (recoverable send or
///   repayable receive); ordinary money can never be a principal.
/// - The repayment transaction must be the opposite direction and marked
///   non-obligation, so one transaction cannot be both principal and repayment.
/// - Both transactions must belong to the same entity.
/// - An allocation cannot exceed either side's remaining amount.
/// - Allocations are stored as integer paise and never create new totals;
///   they only reduce the principal's remaining obligation.
class SettlementRepository {
  SettlementRepository(this._database, [this._activity]);
  final AppDatabase _database;
  final ActivityLogRepository? _activity;

  Future<void> _log({
    required String action,
    int? entityId,
    int? transactionId,
    required String description,
    DatabaseExecutor? executor,
  }) async {
    await _activity?.log(
      action: action,
      entityId: entityId,
      transactionId: transactionId,
      description: description,
      executor: executor,
    );
  }

  Future<List<ReceivableAllocation>> allocationsForRecoverable(
    int recoverableSendId,
  ) async {
    final db = await _database.database;
    final rows = await db.query(
      'receivable_allocations',
      where: 'recoverable_transaction_id = ?',
      whereArgs: [recoverableSendId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(ReceivableAllocation.fromMap).toList();
  }

  Future<List<ReceivableAllocation>> allocationsForReceive(
    int receiveTransactionId,
  ) async {
    final db = await _database.database;
    final rows = await db.query(
      'receivable_allocations',
      where: 'receive_transaction_id = ?',
      whereArgs: [receiveTransactionId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(ReceivableAllocation.fromMap).toList();
  }

  Future<int> allocatedToRecoverable(
    int recoverableSendId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(a.allocated_amount_paise),0) AS total FROM receivable_allocations a '
      'WHERE a.recoverable_transaction_id = ? '
      'AND EXISTS (SELECT 1 FROM transactions r WHERE r.id = a.receive_transaction_id AND r.deleted_at IS NULL)',
      [recoverableSendId],
    );
    return (rows.first['total'] as num?)?.toInt() ?? 0;
  }

  Future<int> allocatedFromReceive(
    int receiveTransactionId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(a.allocated_amount_paise),0) AS total FROM receivable_allocations a '
      'WHERE a.receive_transaction_id = ? '
      'AND EXISTS (SELECT 1 FROM transactions s WHERE s.id = a.recoverable_transaction_id AND s.deleted_at IS NULL)',
      [receiveTransactionId],
    );
    return (rows.first['total'] as num?)?.toInt() ?? 0;
  }

  Future<SettlementSummary> summaryForRecoverable(int recoverableSendId) async {
    final db = await _database.database;
    final tx = await _txRow(db, recoverableSendId);
    final original = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedToRecoverable(
      recoverableSendId,
      executor: db,
    );
    final allocations = await allocationsForRecoverable(recoverableSendId);
    return SettlementSummary(
      originalPaise: original,
      allocatedPaise: allocated,
      allocations: allocations,
    );
  }

  Future<
    ({
      int receivedPaise,
      int allocatedPaise,
      int unallocatedPaise,
      List<ReceivableAllocation> allocations,
    })
  >
  summaryForReceive(int receiveTransactionId) async {
    final db = await _database.database;
    final tx = await _txRow(db, receiveTransactionId);
    final received = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedFromReceive(
      receiveTransactionId,
      executor: db,
    );
    final allocations = await allocationsForReceive(receiveTransactionId);
    final unallocated = (received - allocated) < 0 ? 0 : (received - allocated);
    return (
      receivedPaise: received,
      allocatedPaise: allocated,
      unallocatedPaise: unallocated,
      allocations: allocations,
    );
  }

  Future<List<PayableAllocation>> allocationsForPayable(
    int payableTransactionId,
  ) async {
    final db = await _database.database;
    final rows = await db.query(
      'payable_allocations',
      where: 'payable_transaction_id = ?',
      whereArgs: [payableTransactionId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(PayableAllocation.fromMap).toList();
  }

  Future<List<PayableAllocation>> allocationsForRepaymentSend(
    int repaymentTransactionId,
  ) async {
    final db = await _database.database;
    final rows = await db.query(
      'payable_allocations',
      where: 'repayment_transaction_id = ?',
      whereArgs: [repaymentTransactionId],
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(PayableAllocation.fromMap).toList();
  }

  Future<int> allocatedToPayable(
    int payableTransactionId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(a.allocated_amount_paise),0) AS total FROM payable_allocations a '
      'WHERE a.payable_transaction_id = ? '
      'AND EXISTS (SELECT 1 FROM transactions s WHERE s.id = a.repayment_transaction_id AND s.deleted_at IS NULL)',
      [payableTransactionId],
    );
    return (rows.first['total'] as num?)?.toInt() ?? 0;
  }

  Future<int> allocatedFromRepaymentSend(
    int repaymentTransactionId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final rows = await db.rawQuery(
      'SELECT COALESCE(SUM(a.allocated_amount_paise),0) AS total FROM payable_allocations a '
      'WHERE a.repayment_transaction_id = ? '
      'AND EXISTS (SELECT 1 FROM transactions p WHERE p.id = a.payable_transaction_id AND p.deleted_at IS NULL)',
      [repaymentTransactionId],
    );
    return (rows.first['total'] as num?)?.toInt() ?? 0;
  }

  Future<PayableSettlementSummary> summaryForPayable(
    int payableTransactionId,
  ) async {
    final db = await _database.database;
    final tx = await _txRow(db, payableTransactionId);
    final original = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedToPayable(
      payableTransactionId,
      executor: db,
    );
    final allocations = await allocationsForPayable(payableTransactionId);
    return PayableSettlementSummary(
      originalPaise: original,
      allocatedPaise: allocated,
      allocations: allocations,
    );
  }

  Future<
    ({
      int sentPaise,
      int allocatedPaise,
      int unallocatedPaise,
      List<PayableAllocation> allocations,
    })
  >
  summaryForRepaymentSend(int repaymentTransactionId) async {
    final db = await _database.database;
    final tx = await _txRow(db, repaymentTransactionId);
    final sent = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedFromRepaymentSend(
      repaymentTransactionId,
      executor: db,
    );
    final allocations = await allocationsForRepaymentSend(
      repaymentTransactionId,
    );
    final unallocated = (sent - allocated) < 0 ? 0 : (sent - allocated);
    return (
      sentPaise: sent,
      allocatedPaise: allocated,
      unallocatedPaise: unallocated,
      allocations: allocations,
    );
  }

  /// Removes/trim allocations that are no longer valid after a transaction edit.
  /// Must be called inside a transaction when amounts/entity/type changed.
  Future<void> reconcileForTransaction(
    DatabaseExecutor txn,
    int transactionId,
  ) => reconcile(txn, transactionId);

  static Future<void> reconcile(DatabaseExecutor txn, int transactionId) async {
    final rows = await txn.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [transactionId],
      limit: 1,
    );
    if (rows.isEmpty) {
      // transaction deleted; FK cascade handles allocations
      return;
    }
    final tx = rows.first;
    final type = transactionTypeFromDb(tx['transaction_type']);
    final entityId = (tx['entity_id'] as num?)?.toInt();
    final amount = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final isRecoverable = ((tx['is_recoverable'] as num?)?.toInt() ?? 1) == 1;
    final isRepayable = ((tx['is_repayable'] as num?)?.toInt() ?? 0) == 1;

    if (type == TransactionType.send) {
      // Receivable side: a send cannot be a repayment source for a loan.
      await txn.delete(
        'receivable_allocations',
        where: 'receive_transaction_id = ?',
        whereArgs: [transactionId],
      );
      if (!isRecoverable) {
        // If no longer a recoverable send, remove allocations targeting it.
        await txn.delete(
          'receivable_allocations',
          where: 'recoverable_transaction_id = ?',
          whereArgs: [transactionId],
        );
      } else {
        // Remove allocations where receive tx belongs to different entity
        // or is itself borrowed money (a payable principal).
        await txn.rawDelete(
          '''
          DELETE FROM receivable_allocations
          WHERE recoverable_transaction_id = ?
            AND receive_transaction_id IN (
              SELECT id FROM transactions
              WHERE entity_id != ? OR is_repayable = 1
            )
        ''',
          [transactionId, entityId],
        );
        // Trim if over-allocated by removing newest allocations first.
        await _trimAllocationsForRecoverable(txn, transactionId, amount);
      }

      // Payable side: a send can be a repayment source only when it is not
      // itself a recoverable principal. It can never be the payable principal.
      await txn.delete(
        'payable_allocations',
        where: 'payable_transaction_id = ?',
        whereArgs: [transactionId],
      );
      if (isRecoverable) {
        await txn.delete(
          'payable_allocations',
          where: 'repayment_transaction_id = ?',
          whereArgs: [transactionId],
        );
      } else {
        await txn.rawDelete(
          '''
          DELETE FROM payable_allocations
          WHERE repayment_transaction_id = ?
            AND payable_transaction_id IN (
              SELECT id FROM transactions
              WHERE entity_id != ? OR transaction_type != 'receive' OR is_repayable != 1
            )
        ''',
          [transactionId, entityId],
        );
        await _trimAllocationsForRepaymentSend(txn, transactionId, amount);
      }
    } else {
      // Receivable side: a receive can repay a loan only when it is ordinary
      // (non-repayable) received money.
      await txn.delete(
        'receivable_allocations',
        where: 'recoverable_transaction_id = ?',
        whereArgs: [transactionId],
      );
      if (isRepayable) {
        await txn.delete(
          'receivable_allocations',
          where: 'receive_transaction_id = ?',
          whereArgs: [transactionId],
        );
      } else {
        // Remove allocations where send tx belongs to different entity or is
        // no longer recoverable send.
        await txn.rawDelete(
          '''
          DELETE FROM receivable_allocations
          WHERE receive_transaction_id = ?
            AND recoverable_transaction_id IN (
              SELECT id FROM transactions WHERE entity_id != ? OR transaction_type != 'send' OR is_recoverable != 1
            )
        ''',
          [transactionId, entityId],
        );
        await _trimAllocationsForReceive(txn, transactionId, amount);
      }

      // Payable side: a receive can be a payable principal only when marked
      // repayable. It can never be the sent repayment for a payable.
      await txn.delete(
        'payable_allocations',
        where: 'repayment_transaction_id = ?',
        whereArgs: [transactionId],
      );
      if (!isRepayable) {
        await txn.delete(
          'payable_allocations',
          where: 'payable_transaction_id = ?',
          whereArgs: [transactionId],
        );
      } else {
        await txn.rawDelete(
          '''
          DELETE FROM payable_allocations
          WHERE payable_transaction_id = ?
            AND repayment_transaction_id IN (
              SELECT id FROM transactions
              WHERE entity_id != ? OR transaction_type != 'send' OR is_recoverable != 0
            )
        ''',
          [transactionId, entityId],
        );
        await _trimAllocationsForPayable(txn, transactionId, amount);
      }
    }
  }

  static Future<void> _trimAllocationsForRecoverable(
    DatabaseExecutor txn,
    int recoverableSendId,
    int sendAmount,
  ) async {
    final rows = await txn.query(
      'receivable_allocations',
      where: 'recoverable_transaction_id = ?',
      whereArgs: [recoverableSendId],
      orderBy: 'created_at DESC, id DESC',
    );
    var total = 0;
    for (final r in rows) {
      total += (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
    }
    var over = total - sendAmount;
    if (over <= 0) return;
    for (final r in rows) {
      if (over <= 0) break;
      final id = (r['id'] as num).toInt();
      final amt = (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      if (amt <= over) {
        await txn.delete(
          'receivable_allocations',
          where: 'id = ?',
          whereArgs: [id],
        );
        over -= amt;
      } else {
        await txn.update(
          'receivable_allocations',
          {'allocated_amount_paise': amt - over},
          where: 'id = ?',
          whereArgs: [id],
        );
        over = 0;
      }
    }
  }

  static Future<void> _trimAllocationsForReceive(
    DatabaseExecutor txn,
    int receiveId,
    int receiveAmount,
  ) async {
    final rows = await txn.query(
      'receivable_allocations',
      where: 'receive_transaction_id = ?',
      whereArgs: [receiveId],
      orderBy: 'created_at DESC, id DESC',
    );
    var total = 0;
    for (final r in rows) {
      total += (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
    }
    var over = total - receiveAmount;
    if (over <= 0) return;
    for (final r in rows) {
      if (over <= 0) break;
      final id = (r['id'] as num).toInt();
      final amt = (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      if (amt <= over) {
        await txn.delete(
          'receivable_allocations',
          where: 'id = ?',
          whereArgs: [id],
        );
        over -= amt;
      } else {
        await txn.update(
          'receivable_allocations',
          {'allocated_amount_paise': amt - over},
          where: 'id = ?',
          whereArgs: [id],
        );
        over = 0;
      }
    }
  }

  static Future<void> _trimAllocationsForPayable(
    DatabaseExecutor txn,
    int payableTransactionId,
    int payableAmount,
  ) async {
    final rows = await txn.query(
      'payable_allocations',
      where: 'payable_transaction_id = ?',
      whereArgs: [payableTransactionId],
      orderBy: 'created_at DESC, id DESC',
    );
    var total = 0;
    for (final r in rows) {
      total += (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
    }
    var over = total - payableAmount;
    if (over <= 0) return;
    for (final r in rows) {
      if (over <= 0) break;
      final id = (r['id'] as num).toInt();
      final amt = (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      if (amt <= over) {
        await txn.delete(
          'payable_allocations',
          where: 'id = ?',
          whereArgs: [id],
        );
        over -= amt;
      } else {
        await txn.update(
          'payable_allocations',
          {'allocated_amount_paise': amt - over},
          where: 'id = ?',
          whereArgs: [id],
        );
        over = 0;
      }
    }
  }

  static Future<void> _trimAllocationsForRepaymentSend(
    DatabaseExecutor txn,
    int repaymentTransactionId,
    int repaymentAmount,
  ) async {
    final rows = await txn.query(
      'payable_allocations',
      where: 'repayment_transaction_id = ?',
      whereArgs: [repaymentTransactionId],
      orderBy: 'created_at DESC, id DESC',
    );
    var total = 0;
    for (final r in rows) {
      total += (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
    }
    var over = total - repaymentAmount;
    if (over <= 0) return;
    for (final r in rows) {
      if (over <= 0) break;
      final id = (r['id'] as num).toInt();
      final amt = (r['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      if (amt <= over) {
        await txn.delete(
          'payable_allocations',
          where: 'id = ?',
          whereArgs: [id],
        );
        over -= amt;
      } else {
        await txn.update(
          'payable_allocations',
          {'allocated_amount_paise': amt - over},
          where: 'id = ?',
          whereArgs: [id],
        );
        over = 0;
      }
    }
  }

  /// Outstanding recoverable sends for an entity (for allocation picker).
  Future<List<Map<String, Object?>>> outstandingRecoverableSends(
    int entityId,
  ) async {
    final db = await _database.database;
    return db.rawQuery(
      '''
      SELECT t.id, t.amount_paise, t.transaction_date, t.transaction_time, t.description,
        COALESCE(a.allocated, 0) AS allocated_paise,
        (t.amount_paise - COALESCE(a.allocated, 0)) AS remaining_paise
      FROM transactions t
      LEFT JOIN (
        SELECT a.recoverable_transaction_id, SUM(a.allocated_amount_paise) AS allocated
        FROM receivable_allocations a
        WHERE EXISTS (SELECT 1 FROM transactions r
          WHERE r.id = a.receive_transaction_id AND r.deleted_at IS NULL)
        GROUP BY a.recoverable_transaction_id
      ) a ON a.recoverable_transaction_id = t.id
      WHERE t.entity_id = ? AND t.transaction_type = 'send' AND t.is_recoverable = 1
        AND t.deleted_at IS NULL
        AND (t.amount_paise - COALESCE(a.allocated, 0)) > 0
      ORDER BY t.transaction_date ASC, t.transaction_time ASC, t.id ASC
    ''',
      [entityId],
    );
  }

  /// Outstanding repayable receives for an entity (for allocation picker).
  Future<List<Map<String, Object?>>> outstandingRepayableReceives(
    int entityId,
  ) async {
    final db = await _database.database;
    return db.rawQuery(
      '''
      SELECT t.id, t.amount_paise, t.transaction_date, t.transaction_time, t.description,
        COALESCE(a.allocated, 0) AS allocated_paise,
        (t.amount_paise - COALESCE(a.allocated, 0)) AS remaining_paise
      FROM transactions t
      LEFT JOIN (
        SELECT a.payable_transaction_id, SUM(a.allocated_amount_paise) AS allocated
        FROM payable_allocations a
        WHERE EXISTS (SELECT 1 FROM transactions s
          WHERE s.id = a.repayment_transaction_id AND s.deleted_at IS NULL)
        GROUP BY a.payable_transaction_id
      ) a ON a.payable_transaction_id = t.id
      WHERE t.entity_id = ? AND t.transaction_type = 'receive' AND t.is_repayable = 1
        AND t.deleted_at IS NULL
        AND (t.amount_paise - COALESCE(a.allocated, 0)) > 0
      ORDER BY t.transaction_date ASC, t.transaction_time ASC, t.id ASC
    ''',
      [entityId],
    );
  }

  Future<Map<String, Object?>> _txRow(DatabaseExecutor db, int id) async {
    final rows = await db.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) throw SettlementException('Transaction not found.');
    final row = rows.first;
    if (row['deleted_at'] != null) {
      throw SettlementException('Transaction is in trash.');
    }
    return row;
  }

  /// Returns remaining due for a recoverable send (original - allocated).
  Future<int> remainingDue(
    int recoverableSendId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final tx = await _txRow(db, recoverableSendId);
    final amount = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedToRecoverable(
      recoverableSendId,
      executor: db,
    );
    final remaining = amount - allocated;
    return remaining < 0 ? 0 : remaining;
  }

  /// Returns unallocated amount for a receive transaction.
  Future<int> unallocatedReceive(
    int receiveTransactionId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final tx = await _txRow(db, receiveTransactionId);
    final amount = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedFromReceive(
      receiveTransactionId,
      executor: db,
    );
    final remaining = amount - allocated;
    return remaining < 0 ? 0 : remaining;
  }

  /// Returns remaining due for a repayable receive (original - allocated).
  Future<int> remainingPayable(
    int payableTransactionId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final tx = await _txRow(db, payableTransactionId);
    final amount = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedToPayable(
      payableTransactionId,
      executor: db,
    );
    final remaining = amount - allocated;
    return remaining < 0 ? 0 : remaining;
  }

  /// Returns unallocated amount for a repayment send.
  Future<int> unallocatedRepaymentSend(
    int repaymentTransactionId, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    final tx = await _txRow(db, repaymentTransactionId);
    final amount = (tx['amount_paise'] as num?)?.toInt() ?? 0;
    final allocated = await allocatedFromRepaymentSend(
      repaymentTransactionId,
      executor: db,
    );
    final remaining = amount - allocated;
    return remaining < 0 ? 0 : remaining;
  }

  /// Creates a manual allocation. Validates all rules.
  Future<int> allocate({
    required int recoverableTransactionId,
    required int receiveTransactionId,
    required int amountPaise,
  }) async {
    if (amountPaise <= 0) {
      throw SettlementException('Allocation amount must be greater than zero.');
    }
    final db = await _database.database;
    return db.transaction<int>((txn) async {
      final send = await _txRow(txn, recoverableTransactionId);
      final recv = await _txRow(txn, receiveTransactionId);

      final sendType = transactionTypeFromDb(send['transaction_type']);
      final recvType = transactionTypeFromDb(recv['transaction_type']);
      if (sendType != TransactionType.send) {
        throw SettlementException(
          'Allocations can only target a Send transaction.',
        );
      }
      if (recvType != TransactionType.receive) {
        throw SettlementException(
          'Only a Receive transaction can be allocated.',
        );
      }
      final isRecoverable =
          ((send['is_recoverable'] as num?)?.toInt() ?? 1) == 1;
      if (!isRecoverable) {
        throw SettlementException(
          'This Send transaction is marked non-recoverable (gift/expense).',
        );
      }
      final recvRepayable = ((recv['is_repayable'] as num?)?.toInt() ?? 0) == 1;
      if (recvRepayable) {
        throw SettlementException(
          'Borrowed money marked "need to repay" cannot also repay a recoverable send.',
        );
      }
      final sendEntity = (send['entity_id'] as num?)?.toInt();
      final recvEntity = (recv['entity_id'] as num?)?.toInt();
      if (sendEntity == null ||
          recvEntity == null ||
          sendEntity != recvEntity) {
        throw SettlementException(
          'Repayment allocation must be for the same entity.',
        );
      }

      final sendRemaining = await remainingDue(
        recoverableTransactionId,
        executor: txn,
      );
      if (amountPaise > sendRemaining) {
        throw SettlementException('Allocation exceeds remaining due.');
      }
      final recvRemaining = await unallocatedReceive(
        receiveTransactionId,
        executor: txn,
      );
      if (amountPaise > recvRemaining) {
        throw SettlementException(
          'Allocation exceeds the receive amount available.',
        );
      }

      final now = DateTime.now().toUtc().toIso8601String();
      final id = await txn.insert('receivable_allocations', {
        'recoverable_transaction_id': recoverableTransactionId,
        'receive_transaction_id': receiveTransactionId,
        'allocated_amount_paise': amountPaise,
        'created_at': now,
      });
      await _log(
        action: 'settlement.allocated',
        entityId: sendEntity,
        transactionId: recoverableTransactionId,
        description:
            'Linked $amountPaise paise from Receive TX #$receiveTransactionId to recoverable Send TX #$recoverableTransactionId',
        executor: txn,
      );
      return id;
    });
  }

  /// Deletes one allocation (manual reversal). Does not touch transactions.
  Future<void> deleteAllocation(int allocationId) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'receivable_allocations',
        where: 'id = ?',
        whereArgs: [allocationId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final row = rows.first;
      final sendId = (row['recoverable_transaction_id'] as num?)?.toInt();
      final receiveId = (row['receive_transaction_id'] as num?)?.toInt();
      final amount = (row['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      await txn.delete(
        'receivable_allocations',
        where: 'id = ?',
        whereArgs: [allocationId],
      );
      await _log(
        action: 'settlement.allocation_removed',
        transactionId: sendId,
        description:
            'Removed $amount paise repayment link from Receive TX #$receiveId',
        executor: txn,
      );
    });
  }

  /// FIFO allocation: allocate [amountPaise] from a receive transaction across
  /// oldest outstanding recoverable sends for the same entity.
  /// Returns created allocation ids. Does not over-allocate.
  Future<List<int>> allocateFifo({
    required int receiveTransactionId,
    int? amountPaise,
  }) async {
    final db = await _database.database;
    return db.transaction<List<int>>((txn) async {
      final recv = await _txRow(txn, receiveTransactionId);
      final recvType = transactionTypeFromDb(recv['transaction_type']);
      if (recvType != TransactionType.receive) {
        throw SettlementException(
          'FIFO allocation requires a Receive transaction.',
        );
      }
      if (((recv['is_repayable'] as num?)?.toInt() ?? 0) == 1) {
        throw SettlementException(
          'Borrowed money marked "need to repay" cannot be allocated FIFO to a recoverable send.',
        );
      }
      final entityId = (recv['entity_id'] as num?)?.toInt();
      if (entityId == null) {
        throw SettlementException('Receive transaction has no entity.');
      }
      var remainingToAllocate =
          amountPaise ??
          await unallocatedReceive(receiveTransactionId, executor: txn);
      final recvAvailable = await unallocatedReceive(
        receiveTransactionId,
        executor: txn,
      );
      if (remainingToAllocate > recvAvailable) {
        remainingToAllocate = recvAvailable;
      }
      if (remainingToAllocate <= 0) return <int>[];

      final sends = await txn.query(
        'transactions',
        where: "entity_id = ? AND transaction_type = 'send' AND is_recoverable = 1",
        whereArgs: [entityId],
        orderBy: 'transaction_date ASC, transaction_time ASC, id ASC',
      );
      final ids = <int>[];
      final now = DateTime.now().toUtc().toIso8601String();
      for (final send in sends) {
        if (remainingToAllocate <= 0) break;
        final sendId = (send['id'] as num?)!.toInt();
        final due = await remainingDue(sendId, executor: txn);
        if (due <= 0) continue;
        final alloc = due < remainingToAllocate ? due : remainingToAllocate;
        final id = await txn.insert('receivable_allocations', {
          'recoverable_transaction_id': sendId,
          'receive_transaction_id': receiveTransactionId,
          'allocated_amount_paise': alloc,
          'created_at': now,
        });
        await _log(
          action: 'settlement.allocated',
          entityId: entityId,
          transactionId: sendId,
          description:
              'FIFO linked $alloc paise from Receive TX '
              '#$receiveTransactionId to recoverable Send TX #$sendId',
          executor: txn,
        );
        ids.add(id);
        remainingToAllocate -= alloc;
      }
      return ids;
    });
  }

  /// Creates a manual payable allocation: a non-recoverable SEND repays part
  /// or all of a repayable RECEIVE for the same entity.
  Future<int> allocatePayable({
    required int payableTransactionId,
    required int repaymentTransactionId,
    required int amountPaise,
  }) async {
    if (amountPaise <= 0) {
      throw SettlementException('Allocation amount must be greater than zero.');
    }
    final db = await _database.database;
    return db.transaction<int>((txn) async {
      final payable = await _txRow(txn, payableTransactionId);
      final repayment = await _txRow(txn, repaymentTransactionId);

      final payableType = transactionTypeFromDb(payable['transaction_type']);
      final repaymentType = transactionTypeFromDb(
        repayment['transaction_type'],
      );
      if (payableType != TransactionType.receive) {
        throw SettlementException(
          'Payable allocations can only target a Receive transaction.',
        );
      }
      if (repaymentType != TransactionType.send) {
        throw SettlementException(
          'Only a Send transaction can repay borrowed money.',
        );
      }
      final isRepayable =
          ((payable['is_repayable'] as num?)?.toInt() ?? 0) == 1;
      if (!isRepayable) {
        throw SettlementException(
          'This Receive is marked non-repayable (ordinary money received).',
        );
      }
      final repaymentRecoverable =
          ((repayment['is_recoverable'] as num?)?.toInt() ?? 1) == 1;
      if (repaymentRecoverable) {
        throw SettlementException(
          'A recoverable Send cannot also repay borrowed money. Mark the repayment as "expect repayment: No".',
        );
      }
      final payableEntity = (payable['entity_id'] as num?)?.toInt();
      final repaymentEntity = (repayment['entity_id'] as num?)?.toInt();
      if (payableEntity == null ||
          repaymentEntity == null ||
          payableEntity != repaymentEntity) {
        throw SettlementException(
          'Repayment allocation must be for the same entity.',
        );
      }

      final payableRemaining = await remainingPayable(
        payableTransactionId,
        executor: txn,
      );
      if (amountPaise > payableRemaining) {
        throw SettlementException('Allocation exceeds remaining payable.');
      }
      final repaymentRemaining = await unallocatedRepaymentSend(
        repaymentTransactionId,
        executor: txn,
      );
      if (amountPaise > repaymentRemaining) {
        throw SettlementException(
          'Allocation exceeds the repayment amount available.',
        );
      }

      final now = DateTime.now().toUtc().toIso8601String();
      final id = await txn.insert('payable_allocations', {
        'payable_transaction_id': payableTransactionId,
        'repayment_transaction_id': repaymentTransactionId,
        'allocated_amount_paise': amountPaise,
        'created_at': now,
      });
      await _log(
        action: 'settlement.payable_allocated',
        entityId: payableEntity,
        transactionId: payableTransactionId,
        description:
            'Linked $amountPaise paise from repayment Send TX #$repaymentTransactionId to repayable Receive TX #$payableTransactionId',
        executor: txn,
      );
      return id;
    });
  }

  /// Deletes one payable allocation (manual reversal). Does not touch the
  /// underlying transactions.
  Future<void> deletePayableAllocation(int allocationId) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'payable_allocations',
        where: 'id = ?',
        whereArgs: [allocationId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final row = rows.first;
      final payableId = (row['payable_transaction_id'] as num?)?.toInt();
      final repaymentId = (row['repayment_transaction_id'] as num?)?.toInt();
      final amount = (row['allocated_amount_paise'] as num?)?.toInt() ?? 0;
      await txn.delete(
        'payable_allocations',
        where: 'id = ?',
        whereArgs: [allocationId],
      );
      await _log(
        action: 'settlement.payable_allocation_removed',
        transactionId: payableId,
        description:
            'Removed $amount paise repayment link from Send TX #$repaymentId',
        executor: txn,
      );
    });
  }

  /// FIFO payable allocation: allocate [amountPaise] from a non-recoverable
  /// repayment SEND across oldest outstanding repayable receives for the
  /// same entity. Returns created allocation ids. Does not over-allocate.
  Future<List<int>> allocatePayableFifo({
    required int repaymentTransactionId,
    int? amountPaise,
  }) async {
    final db = await _database.database;
    return db.transaction<List<int>>((txn) async {
      final repayment = await _txRow(txn, repaymentTransactionId);
      final repaymentType = transactionTypeFromDb(
        repayment['transaction_type'],
      );
      if (repaymentType != TransactionType.send) {
        throw SettlementException(
          'FIFO payable allocation requires a Send transaction.',
        );
      }
      if (((repayment['is_recoverable'] as num?)?.toInt() ?? 1) == 1) {
        throw SettlementException(
          'A recoverable Send cannot repay borrowed money FIFO. Mark it "expect repayment: No" first.',
        );
      }
      final entityId = (repayment['entity_id'] as num?)?.toInt();
      if (entityId == null) {
        throw SettlementException('Repayment transaction has no entity.');
      }
      var remainingToAllocate =
          amountPaise ??
          await unallocatedRepaymentSend(repaymentTransactionId, executor: txn);
      final repaymentAvailable = await unallocatedRepaymentSend(
        repaymentTransactionId,
        executor: txn,
      );
      if (remainingToAllocate > repaymentAvailable) {
        remainingToAllocate = repaymentAvailable;
      }
      if (remainingToAllocate <= 0) return <int>[];

      final payables = await txn.query(
        'transactions',
        where: "entity_id = ? AND transaction_type = 'receive' AND is_repayable = 1",
        whereArgs: [entityId],
        orderBy: 'transaction_date ASC, transaction_time ASC, id ASC',
      );
      final ids = <int>[];
      final now = DateTime.now().toUtc().toIso8601String();
      for (final payable in payables) {
        if (remainingToAllocate <= 0) break;
        final payableId = (payable['id'] as num?)!.toInt();
        final due = await remainingPayable(payableId, executor: txn);
        if (due <= 0) continue;
        final alloc = due < remainingToAllocate ? due : remainingToAllocate;
        final id = await txn.insert('payable_allocations', {
          'payable_transaction_id': payableId,
          'repayment_transaction_id': repaymentTransactionId,
          'allocated_amount_paise': alloc,
          'created_at': now,
        });
        await _log(
          action: 'settlement.payable_allocated',
          entityId: entityId,
          transactionId: payableId,
          description:
              'FIFO linked $alloc paise from repayment Send TX '
              '#$repaymentTransactionId to repayable Receive TX #$payableId',
          executor: txn,
        );
        ids.add(id);
        remainingToAllocate -= alloc;
      }
      return ids;
    });
  }
}
