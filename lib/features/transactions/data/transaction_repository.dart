import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/services/finance_service.dart';
import '../../../core/utils/app_date.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/sync_ids.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/models/ledger_transaction.dart';
import '../../activity/data/activity_log_repository.dart';
import 'organization_repository.dart';
import 'settlement_repository.dart';

/// Reads and writes transactions. Balances are never updated directly here;
/// every balance is derived from these rows on demand.
class TransactionRepository {
  TransactionRepository(this._database, this._activity)
    : _organization = OrganizationRepository(_database, _activity);

  final AppDatabase _database;
  final ActivityLogRepository _activity;
  final OrganizationRepository _organization;

  /// Optional hook fired after a successful mutation. The app wires this to
  /// shared-book auto-sync (best-effort, fire-and-forget); null = no hook.
  void Function()? onDataMutated;

  static const String _joinedSelect = '''
    SELECT t.*, e.name AS entity_name, e.type AS entity_type,
      c.name AS category_name, c.color_value AS category_color_value
    FROM transactions t
    JOIN entities e ON e.id = t.entity_id
    LEFT JOIN categories c ON c.id = t.category_id
  ''';

  Future<int> create({
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    PaymentMode? paymentMode,
    String? paymentModeKey,
    required DateTime date,
    required String time,
    String? description,
    String? location,
    bool isRecoverable = true,
    bool isRepayable = false,
    String currencyCode = 'INR',
    int? originalAmountMinor,
    int? currencyRateMicro,
    DateTime? dueDate,
    DateTime? expectedReturnDate,
    int? categoryId,
    List<int> tagIds = const [],
    List<TransactionAttachment> attachments = const [],
  }) async {
    final code = currencyCode.trim().toUpperCase();
    final effectivePaise = _effectiveInrPaise(
      amountPaise: amountPaise,
      currencyCode: code,
      originalAmountMinor: originalAmountMinor,
      currencyRateMicro: currencyRateMicro,
    );
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    // "Recoverable" only applies to money sent; "repayable" only to receives.
    final recoverable = type == TransactionType.send ? isRecoverable : true;
    final repayable = type == TransactionType.receive && isRepayable;
    final obligation =
        (type == TransactionType.send && recoverable) || repayable;
    final modeKey = normalizePaymentModeKey(
      paymentModeKey ?? paymentMode?.name ?? PaymentMode.other.name,
    );
    // In a virtual book, stamp the local member's name (asked when the book
    // was created/joined) as this entry's creator. Personal books have no
    // such setting, so created_by stays null there. Editing a transaction
    // later never changes the original creator.
    final memberRows = await db.query(
      'settings',
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: [AppConstants.settingVirtualMemberName],
      limit: 1,
    );
    final createdBy = memberRows.isEmpty
        ? null
        : _emptyToNull(memberRows.first['setting_value'] as String?);
    final createdId = await db.transaction<int>((txn) async {
      final id = await txn.insert('transactions', {
        'entity_id': entityId,
        'transaction_type': type.name,
        'amount_paise': effectivePaise,
        'payment_mode': modeKey,
        'transaction_date': AppDate.isoDate(date),
        'transaction_time': time,
        'description': _emptyToNull(description),
        'location': _emptyToNull(location),
        'is_recoverable': recoverable ? 1 : 0,
        'is_repayable': repayable ? 1 : 0,
        'currency_code': code,
        'original_amount_minor': code == 'INR' ? null : originalAmountMinor,
        'currency_rate_micro': code == 'INR' ? null : currencyRateMicro,
        'due_date': !obligation || dueDate == null
            ? null
            : AppDate.isoDate(dueDate),
        'expected_return_date': !obligation || expectedReturnDate == null
            ? null
            : AppDate.isoDate(expectedReturnDate),
        'category_id': categoryId,
        // Stable cross-device Transaction ID, assigned once at creation.
        'sync_id': SyncIds.newSyncId(),
        'created_by': createdBy,
        'created_at': now,
        'updated_at': now,
      });
      await OrganizationRepository.replaceTags(txn, id, tagIds);
      for (final attachment in attachments) {
        await txn.insert('attachments', {
          'transaction_id': id,
          'file_path': attachment.filePath,
          'file_type': attachment.fileType,
          'file_name': attachment.fileName,
          'created_at': now,
        });
      }
      await _activity.log(
        action: 'transaction.created',
        entityId: entityId,
        transactionId: id,
        description:
            '${type.label} ${_rupee(effectivePaise)} (${paymentModeLabelFromKey(modeKey)})',
        executor: txn,
      );
      return id;
    });
    onDataMutated?.call();
    return createdId;
  }

  Future<void> update({
    required int id,
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    PaymentMode? paymentMode,
    String? paymentModeKey,
    required DateTime date,
    required String time,
    String? description,
    String? location,
    bool isRecoverable = true,
    bool isRepayable = false,
    String currencyCode = 'INR',
    int? originalAmountMinor,
    int? currencyRateMicro,
    DateTime? dueDate,
    DateTime? expectedReturnDate,
    int? categoryId,
    List<int> tagIds = const [],
    List<TransactionAttachment> attachments = const [],
  }) async {
    final code = currencyCode.trim().toUpperCase();
    final effectivePaise = _effectiveInrPaise(
      amountPaise: amountPaise,
      currencyCode: code,
      originalAmountMinor: originalAmountMinor,
      currencyRateMicro: currencyRateMicro,
    );
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    final recoverable = type == TransactionType.send ? isRecoverable : true;
    final repayable = type == TransactionType.receive && isRepayable;
    final obligation =
        (type == TransactionType.send && recoverable) || repayable;
    final modeKey = normalizePaymentModeKey(
      paymentModeKey ?? paymentMode?.name ?? PaymentMode.other.name,
    );
    await db.transaction((txn) async {
      final existing = await txn.query(
        'transactions',
        columns: ['deleted_at'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (existing.isNotEmpty && existing.first['deleted_at'] != null) {
        throw ArgumentError('Transaction is in trash. Restore it first.');
      }
      await txn.update(
        'transactions',
        {
          'entity_id': entityId,
          'transaction_type': type.name,
          'amount_paise': effectivePaise,
          'payment_mode': modeKey,
          'transaction_date': AppDate.isoDate(date),
          'transaction_time': time,
          'description': _emptyToNull(description),
          'location': _emptyToNull(location),
          'is_recoverable': recoverable ? 1 : 0,
          'is_repayable': repayable ? 1 : 0,
          'currency_code': code,
          'original_amount_minor': code == 'INR' ? null : originalAmountMinor,
          'currency_rate_micro': code == 'INR' ? null : currencyRateMicro,
          'due_date': !obligation || dueDate == null
              ? null
              : AppDate.isoDate(dueDate),
          'expected_return_date': !obligation || expectedReturnDate == null
              ? null
              : AppDate.isoDate(expectedReturnDate),
          'category_id': categoryId,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await OrganizationRepository.replaceTags(txn, id, tagIds);
      await txn.delete(
        'attachments',
        where: 'transaction_id = ?',
        whereArgs: [id],
      );
      for (final attachment in attachments) {
        await txn.insert('attachments', {
          'transaction_id': id,
          'file_path': attachment.filePath,
          'file_type': attachment.fileType,
          'file_name': attachment.fileName,
          'created_at': attachment.id == null
              ? now
              : attachment.createdAt.toUtc().toIso8601String(),
        });
      }
      await SettlementRepository.reconcile(txn, id);
      await _activity.log(
        action: 'transaction.updated',
        entityId: entityId,
        transactionId: id,
        description:
            'Updated ${type.label.toLowerCase()} ${_rupee(amountPaise)}',
        executor: txn,
      );
    });
    onDataMutated?.call();
  }

  /// Moves a transaction to trash (soft delete). The row, its allocations
  /// and attachment files are preserved so it can be restored; live queries
  /// exclude it immediately. Returns an empty list for backward compatibility
  /// with callers that used to delete returned attachment files — files are
  /// only removed by [purge] / [purgeAllDeleted].
  Future<List<TransactionAttachment>> delete(int id) async {
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'transactions',
        columns: ['entity_id'],
        where: 'id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      await txn.update(
        'transactions',
        {'deleted_at': now, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [id],
      );
      await _activity.log(
        action: 'transaction.deleted',
        entityId: (rows.first['entity_id'] as num?)?.toInt(),
        transactionId: id,
        description: 'Moved transaction #$id to trash',
        executor: txn,
      );
    });
    onDataMutated?.call();
    return const [];
  }

  /// Moves many transactions to trash in one database transaction.
  Future<List<TransactionAttachment>> deleteMany(Iterable<int> ids) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return const [];
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      for (final id in unique) {
        final rows = await txn.query(
          'transactions',
          columns: ['entity_id'],
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [id],
        );
        if (rows.isEmpty) continue;
        await txn.update(
          'transactions',
          {'deleted_at': now, 'updated_at': now},
          where: 'id = ?',
          whereArgs: [id],
        );
        await _activity.log(
          action: 'transaction.deleted',
          entityId: (rows.first['entity_id'] as num?)?.toInt(),
          transactionId: id,
          description: 'Moved transaction #$id to trash (bulk)',
          executor: txn,
        );
      }
    });
    onDataMutated?.call();
    return const [];
  }

  /// Trashed transactions, most recently deleted first.
  Future<List<LedgerTransaction>> listDeleted() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '$_joinedSelect WHERE t.deleted_at IS NOT NULL '
      'ORDER BY t.deleted_at DESC, t.id DESC',
    );
    final tagMap = await _organization.tagsForTransactions(
      rows.map((row) => (row['id'] as num).toInt()),
    );
    final result = <LedgerTransaction>[];
    for (final row in rows) {
      final id = (row['id'] as num).toInt();
      final attachments = await _attachmentsWith(db, id);
      result.add(
        LedgerTransaction.fromJoinedMap(
          row,
          attachments: attachments,
          tags: tagMap[id] ?? const [],
        ),
      );
    }
    return result;
  }

  /// Restores a trashed transaction and reconciles any settlement
  /// allocations that stopped being valid while it was in trash.
  Future<void> restore(int id) async {
    final db = await _database.database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'transactions',
        columns: ['entity_id'],
        where: 'id = ? AND deleted_at IS NOT NULL',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      await txn.update(
        'transactions',
        {'deleted_at': null, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [id],
      );
      await SettlementRepository.reconcile(txn, id);
      await _activity.log(
        action: 'transaction.restored',
        entityId: (rows.first['entity_id'] as num?)?.toInt(),
        transactionId: id,
        description: 'Restored transaction #$id from trash',
        executor: txn,
      );
    });
    onDataMutated?.call();
  }

  /// Permanently deletes one trashed transaction (and, by cascade, its
  /// allocations and attachment rows). Returns attachment records whose
  /// physical files the caller should remove after commit.
  Future<List<TransactionAttachment>> purge(int id) async {
    final db = await _database.database;
    final purged = await db.transaction<List<TransactionAttachment>>((
      txn,
    ) async {
      final attachments = await _attachmentsWith(txn, id);
      final rows = await txn.query(
        'transactions',
        columns: ['entity_id', 'deleted_at', 'sync_id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return const <TransactionAttachment>[];
      final purgedSyncId = (rows.first['sync_id'] as String?)?.trim();
      if (purgedSyncId != null && purgedSyncId.isNotEmpty) {
        await AppDatabase.recordTombstone(
          txn,
          purgedSyncId,
          'transaction',
          DateTime.now().toUtc().toIso8601String(),
        );
      }
      await txn.delete('transactions', where: 'id = ?', whereArgs: [id]);
      await _activity.log(
        action: 'transaction.purged',
        entityId: (rows.first['entity_id'] as num?)?.toInt(),
        transactionId: id,
        description: 'Permanently deleted transaction #$id from trash',
        executor: txn,
      );
      return attachments;
    });
    onDataMutated?.call();
    return purged;
  }

  /// Permanently deletes every trashed transaction. Returns all attachment
  /// records whose files the caller should remove after commit.
  Future<List<TransactionAttachment>> purgeAllDeleted() async {
    final deleted = await listDeleted();
    if (deleted.isEmpty) return const [];
    final db = await _database.database;
    final purged = await db.transaction<List<TransactionAttachment>>((
      txn,
    ) async {
      final all = <TransactionAttachment>[];
      for (final transaction in deleted) {
        all.addAll(await _attachmentsWith(txn, transaction.id));
        final purgedSyncId = transaction.syncId?.trim();
        if (purgedSyncId != null && purgedSyncId.isNotEmpty) {
          await AppDatabase.recordTombstone(
            txn,
            purgedSyncId,
            'transaction',
            DateTime.now().toUtc().toIso8601String(),
          );
        }
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [transaction.id],
        );
        await _activity.log(
          action: 'transaction.purged',
          entityId: transaction.entityId,
          transactionId: transaction.id,
          description:
              'Permanently deleted transaction #${transaction.id} from trash',
          executor: txn,
        );
      }
      return all;
    });
    onDataMutated?.call();
    return purged;
  }

  /// Sets (or clears, when [categoryId] is null) the category of many
  /// transactions in one update. Money and balances are never affected.
  Future<int> setCategoryMany(Iterable<int> ids, int? categoryId) async {
    final unique = ids.toSet().toList(growable: false);
    if (unique.isEmpty) return 0;
    final db = await _database.database;
    return db.transaction<int>((txn) async {
      final marks = List.filled(unique.length, '?').join(', ');
      final countRows = await txn.rawQuery(
        'SELECT COUNT(*) AS c FROM transactions '
        'WHERE id IN ($marks) AND deleted_at IS NULL',
        unique,
      );
      final count = Sqflite.firstIntValue(countRows) ?? 0;
      if (count == 0) return 0;
      await txn.rawUpdate(
        'UPDATE transactions SET category_id = ?, updated_at = ? '
        'WHERE id IN ($marks) AND deleted_at IS NULL',
        [categoryId, DateTime.now().toUtc().toIso8601String(), ...unique],
      );
      await _activity.log(
        action: 'transaction.bulk_category',
        description:
            'Set category ${categoryId == null ? '(none)' : '#$categoryId'} '
            'on $count transactions',
        executor: txn,
      );
      return count;
    });
  }

  /// Finds live transactions that look like accidental duplicates of the
  /// given entry: same entity, direction, amount and calendar date, with a
  /// matching (or empty) description. Used only for a save-time warning.
  Future<List<LedgerTransaction>> findLikelyDuplicates({
    required int entityId,
    required TransactionType type,
    required int amountPaise,
    required DateTime date,
    String? description,
    int? excludeId,
  }) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '$_joinedSelect '
      'WHERE t.deleted_at IS NULL '
      'AND t.entity_id = ? AND t.transaction_type = ? '
      'AND t.amount_paise = ? AND t.transaction_date = ? '
      '${excludeId == null ? '' : 'AND t.id <> ? '}'
      'ORDER BY t.transaction_time DESC, t.id DESC',
      [entityId, type.name, amountPaise, AppDate.isoDate(date), ?excludeId],
    );
    final wanted = (description ?? '').trim().toLowerCase();
    final matches = <LedgerTransaction>[];
    for (final row in rows) {
      final candidate = LedgerTransaction.fromJoinedMap(row);
      final existing = (candidate.description ?? '').trim().toLowerCase();
      if (wanted.isEmpty || existing.isEmpty || wanted == existing) {
        matches.add(candidate);
      }
    }
    return matches;
  }

  Future<LedgerTransaction?> getById(int id) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      '$_joinedSelect WHERE t.id = ? AND t.deleted_at IS NULL LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return null;
    final attachments = await getAttachments(id);
    final tagMap = await _organization.tagsForTransactions([id]);
    return LedgerTransaction.fromJoinedMap(
      rows.first,
      attachments: attachments,
      tags: tagMap[id] ?? const [],
    );
  }

  Future<List<TransactionAttachment>> getAttachments(int transactionId) async {
    final db = await _database.database;
    return _attachmentsWith(db, transactionId);
  }

  Future<List<TransactionAttachment>> _attachmentsWith(
    DatabaseExecutor db,
    int transactionId,
  ) async {
    final rows = await db.query(
      'attachments',
      where: 'transaction_id = ?',
      whereArgs: [transactionId],
      orderBy: 'id ASC',
    );
    return rows.map(TransactionAttachment.fromMap).toList();
  }

  Future<List<LedgerTransaction>> query(
    TransactionFilter filter, {
    int? limit,
    int? offset,
  }) async {
    final db = await _database.database;
    // Live queries never include trashed transactions.
    final where = <String>['t.deleted_at IS NULL'];
    final args = <Object?>[];

    if (filter.entityId != null) {
      where.add('t.entity_id = ?');
      args.add(filter.entityId);
    }
    if (filter.entityType != null) {
      where.add('e.type = ?');
      args.add(filter.entityType!.name);
    }
    if (filter.transactionType != null) {
      where.add('t.transaction_type = ?');
      args.add(filter.transactionType!.name);
    }
    final modeKey = filter.paymentModeKey ?? filter.paymentMode?.name;
    if (modeKey != null && modeKey.isNotEmpty) {
      where.add('t.payment_mode = ?');
      args.add(modeKey);
    }
    if (filter.categoryId != null) {
      where.add('t.category_id = ?');
      args.add(filter.categoryId);
    }
    if (filter.tagId != null) {
      where.add(
        'EXISTS (SELECT 1 FROM transaction_tags tt '
        'WHERE tt.transaction_id = t.id AND tt.tag_id = ?)',
      );
      args.add(filter.tagId);
    }
    if (filter.currencyCode != null) {
      where.add('t.currency_code = ?');
      args.add(filter.currencyCode!.toUpperCase());
    }
    switch (filter.obligation) {
      case ObligationFilter.all:
        break;
      case ObligationFilter.recoverable:
        where.add("t.transaction_type = 'send' AND t.is_recoverable = 1");
      case ObligationFilter.nonRecoverable:
        where.add("t.transaction_type = 'send' AND t.is_recoverable = 0");
      case ObligationFilter.repayable:
        where.add("t.transaction_type = 'receive' AND t.is_repayable = 1");
      case ObligationFilter.nonRepayable:
        where.add("t.transaction_type = 'receive' AND t.is_repayable = 0");
    }
    if (filter.dateFrom != null) {
      where.add('t.transaction_date >= ?');
      args.add(AppDate.isoDate(filter.dateFrom!));
    }
    if (filter.dateTo != null) {
      where.add('t.transaction_date <= ?');
      args.add(AppDate.isoDate(filter.dateTo!));
    }
    final location = filter.location?.trim();
    if (location != null && location.isNotEmpty) {
      where.add('t.location LIKE ? COLLATE NOCASE');
      args.add('%$location%');
    }
    if (filter.minAmountPaise != null) {
      where.add('t.amount_paise >= ?');
      args.add(filter.minAmountPaise);
    }
    if (filter.maxAmountPaise != null) {
      where.add('t.amount_paise <= ?');
      args.add(filter.maxAmountPaise);
    }
    final description = filter.description?.trim();
    if (description != null && description.isNotEmpty) {
      // Quick-spend item filter: exact note match, ignoring case/spacing.
      where.add("LOWER(TRIM(COALESCE(t.description, ''))) = LOWER(TRIM(?))");
      args.add(description);
    }
    final creator = filter.createdBy?.trim();
    if (creator != null && creator.isNotEmpty) {
      where.add("LOWER(TRIM(COALESCE(t.created_by, ''))) = LOWER(TRIM(?))");
      args.add(creator);
    }
    final search = filter.query.trim();
    if (search.isNotEmpty) {
      final like = '%$search%';
      final parts = <String>[
        'e.name LIKE ? COLLATE NOCASE',
        't.description LIKE ? COLLATE NOCASE',
        't.created_by LIKE ? COLLATE NOCASE',
        't.location LIKE ? COLLATE NOCASE',
        't.payment_mode LIKE ? COLLATE NOCASE',
        'c.name LIKE ? COLLATE NOCASE',
        // Display-date search: stored ISO dates are searched as DD-MM-YYYY.
        "(substr(t.transaction_date, 9, 2) || '-' || "
            "substr(t.transaction_date, 6, 2) || '-' || "
            "substr(t.transaction_date, 1, 4)) LIKE ?",
        '(CASE '
            "WHEN t.transaction_type = 'send' AND t.is_recoverable = 1 "
            "THEN 'Recoverable expect repayment' "
            "WHEN t.transaction_type = 'send' "
            "THEN 'Non-recoverable gift expense' "
            "WHEN t.is_repayable = 1 "
            "THEN 'Repayable need to repay borrowed payable' "
            "ELSE 'Non-repayable ordinary received' END) "
            'LIKE ? COLLATE NOCASE',
        'EXISTS (SELECT 1 FROM transaction_tags tt '
            'JOIN tags tg ON tg.id = tt.tag_id '
            'WHERE tt.transaction_id = t.id '
            'AND tg.name LIKE ? COLLATE NOCASE)',
      ];
      final searchArgs = List<Object?>.filled(
        parts.length,
        like,
        growable: true,
      );
      // Exact amount and reference matches (e.g. "1000", "1,000.50", "000123").
      final amountPaise = Money.parseToPaise(search);
      if (amountPaise != null) {
        parts.add('t.amount_paise = ?');
        searchArgs.add(amountPaise);
      }
      final referenceId = int.tryParse(search.replaceAll(',', ''));
      if (referenceId != null &&
          RegExp(r'^\d+$').hasMatch(search.replaceAll(',', ''))) {
        parts.add('t.id = ?');
        searchArgs.add(referenceId);
      }
      where.add('(${parts.join(' OR ')})');
      args.addAll(searchArgs);
    }

    final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final limitSql = limit == null ? '' : 'LIMIT $limit';
    final offsetSql = offset == null ? '' : 'OFFSET $offset';
    final rows = await db.rawQuery(
      '$_joinedSelect $whereSql ORDER BY ${_orderBy(filter.sort)} '
      '$limitSql $offsetSql',
      args,
    );
    final tagMap = await _organization.tagsForTransactions(
      rows.map((row) => (row['id'] as num).toInt()),
    );
    return rows
        .map(
          (row) => LedgerTransaction.fromJoinedMap(
            row,
            tags: tagMap[(row['id'] as num).toInt()] ?? const [],
          ),
        )
        .toList();
  }

  /// Distinct virtual-book member names that created entries in this book,
  /// for the "Created by" filter. Empty in personal books.
  Future<List<String>> distinctCreators() async {
    final db = await _database.database;
    final rows = await db.rawQuery('''
      SELECT DISTINCT TRIM(t.created_by) AS creator
      FROM transactions t
      WHERE t.deleted_at IS NULL
        AND t.created_by IS NOT NULL
        AND TRIM(t.created_by) <> ''
      ORDER BY creator COLLATE NOCASE ASC
    ''');
    return [
      for (final row in rows)
        if ((row['creator'] as String?)?.trim().isNotEmpty == true)
          (row['creator'] as String).trim(),
    ];
  }

  Future<List<LedgerTransaction>> recent({int limit = 5}) {
    return query(
      const TransactionFilter(sort: TransactionSort.newest),
      limit: limit,
    );
  }

  Future<List<LedgerTransaction>> forEntity(
    int entityId, {
    TransactionSort sort = TransactionSort.newest,
  }) {
    return query(TransactionFilter(entityId: entityId, sort: sort));
  }

  Future<int> count() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM transactions WHERE deleted_at IS NULL',
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<List<Map<String, Object?>>> rawTransactions() async {
    final db = await _database.database;
    return db.query('transactions', orderBy: 'id ASC');
  }

  Future<List<Map<String, Object?>>> rawAttachments() async {
    final db = await _database.database;
    return db.query('attachments', orderBy: 'id ASC');
  }

  String _orderBy(TransactionSort sort) {
    return switch (sort) {
      TransactionSort.newest =>
        't.transaction_date DESC, t.transaction_time DESC, t.id DESC',
      TransactionSort.oldest =>
        't.transaction_date ASC, t.transaction_time ASC, t.id ASC',
      TransactionSort.highestAmount =>
        't.amount_paise DESC, t.transaction_date DESC, t.id DESC',
      TransactionSort.lowestAmount =>
        't.amount_paise ASC, t.transaction_date DESC, t.id DESC',
    };
  }

  static String? _emptyToNull(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Canonical INR paise for storage. Foreign entries are converted from
  /// their original minor amount using the entry-time rate snapshot.
  static int _effectiveInrPaise({
    required int amountPaise,
    required String currencyCode,
    int? originalAmountMinor,
    int? currencyRateMicro,
  }) {
    if (currencyCode == 'INR') {
      if (amountPaise <= 0) {
        throw ArgumentError('Transaction amount must be greater than zero.');
      }
      return amountPaise;
    }
    if (originalAmountMinor == null ||
        originalAmountMinor <= 0 ||
        currencyRateMicro == null ||
        currencyRateMicro <= 0) {
      throw ArgumentError(
        'Exchange rate unavailable for $currencyCode. Refresh rates and try again.',
      );
    }
    final converted = FinanceService.instance.convertToInrPaise(
      foreignMinorAmount: originalAmountMinor,
      rateMicro: currencyRateMicro,
    );
    if (converted <= 0) {
      throw ArgumentError('Transaction amount must be greater than zero.');
    }
    return converted;
  }

  static String _rupee(int paise) {
    final rupees = paise / 100;
    return '₹${rupees.toStringAsFixed(2)}';
  }
}
