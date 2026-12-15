import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/receivable_allocation.dart';
import '../../../shared/models/settlement_summary.dart';
import '../../activity/data/activity_log_repository.dart';

class SettlementException implements Exception {
  SettlementException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Manages partial-repayment allocations between RECEIVE transactions and
/// recoverable SEND transactions (loans/advances expected back).
///
/// Rules (enforced here):
/// - Only a RECEIVE transaction can be allocated.
/// - Only a recoverable SEND transaction can receive allocations.
/// - Both transactions must belong to the same entity.
/// - An allocation cannot exceed the receive transaction's unallocated amount.
/// - An allocation cannot exceed the recoverable send's remaining due.
/// - Allocations are stored as integer paise.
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
      'SELECT COALESCE(SUM(allocated_amount_paise),0) AS total FROM receivable_allocations WHERE recoverable_transaction_id = ?',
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
      'SELECT COALESCE(SUM(allocated_amount_paise),0) AS total FROM receivable_allocations WHERE receive_transaction_id = ?',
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

    if (type == TransactionType.send) {
      // A transaction cannot be both a repayment source and a loan target.
      await txn.delete(
        'receivable_allocations',
        where: 'receive_transaction_id = ?',
        whereArgs: [transactionId],
      );
      // If no longer a recoverable send, remove all allocations targeting it.
      if (!isRecoverable) {
        await txn.delete(
          'receivable_allocations',
          where: 'recoverable_transaction_id = ?',
          whereArgs: [transactionId],
        );
        return;
      }
      // Remove allocations where receive tx belongs to different entity.
      await txn.rawDelete(
        '''
        DELETE FROM receivable_allocations
        WHERE recoverable_transaction_id = ?
          AND receive_transaction_id IN (
            SELECT id FROM transactions WHERE entity_id != ?
          )
      ''',
        [transactionId, entityId],
      );
      // Trim if over-allocated (amount reduced) by removing newest allocations first.
      await _trimAllocationsForRecoverable(txn, transactionId, amount);
    } else {
      // RECEIVE: it can no longer be the target of a repayment allocation.
      await txn.delete(
        'receivable_allocations',
        where: 'recoverable_transaction_id = ?',
        whereArgs: [transactionId],
      );
      // Remove allocations where send tx belongs to different entity or is no longer recoverable send.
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
        SELECT recoverable_transaction_id, SUM(allocated_amount_paise) AS allocated
        FROM receivable_allocations GROUP BY recoverable_transaction_id
      ) a ON a.recoverable_transaction_id = t.id
      WHERE t.entity_id = ? AND t.transaction_type = 'send' AND t.is_recoverable = 1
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
    return rows.first;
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
}
