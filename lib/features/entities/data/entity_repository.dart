import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/sync_ids.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/models/ledger_entity.dart';
import '../../activity/data/activity_log_repository.dart';

enum EntityDeleteResult { deleted, archived }

/// All reads/writes for entities. Financial values are always aggregated from
/// the database, never cached on the entity row.
class EntityRepository {
  EntityRepository(this._database, this._activity);

  final AppDatabase _database;
  final ActivityLogRepository _activity;

  /// Optional hook fired after a successful mutation (shared-book auto-sync).
  void Function()? onDataMutated;

  Future<int> create(LedgerEntity entity) async {
    final db = await _database.database;
    // Every entity gets a stable sync ID at birth so shared books can match
    // it on other devices regardless of local autoincrement values.
    var prepared = (entity.syncId == null || entity.syncId!.trim().isEmpty)
        ? entity.copyWith(syncId: SyncIds.newSyncId())
        : entity;
    // In a virtual book, stamp the local member's name as the creator (same
    // per-book setting transactions use). Personal books have no such
    // setting, so created_by stays null there.
    if (!prepared.hasCreator) {
      final memberRows = await db.query(
        'settings',
        columns: ['setting_value'],
        where: 'setting_key = ?',
        whereArgs: [AppConstants.settingVirtualMemberName],
        limit: 1,
      );
      final memberName = memberRows.isEmpty
          ? null
          : (memberRows.first['setting_value'] as String?)?.trim();
      if (memberName != null && memberName.isNotEmpty) {
        prepared = prepared.copyWith(createdBy: memberName);
      }
    }
    final withSyncId = prepared;
    final createdId = await db.transaction<int>((txn) async {
      final id = await txn.insert('entities', withSyncId.toMap());
      await _replacePhones(txn, id, withSyncId.allPhones);
      await _activity.log(
        action: 'entity.created',
        entityId: id,
        description:
            'Created ${entity.type.label.toLowerCase()} '
            '"${entity.displayName}"',
        executor: txn,
      );
      return id;
    });
    onDataMutated?.call();
    return createdId;
  }

  Future<void> update(LedgerEntity entity) async {
    final id = entity.id;
    if (id == null) throw ArgumentError('Entity id is required for updates.');
    final db = await _database.database;
    await db.transaction((txn) async {
      final values = entity.toMap()..remove('id');
      // Never lose or silently change an entity's sync identity: keep the
      // incoming value when present, otherwise retain the stored one.
      if (entity.syncId == null || entity.syncId!.trim().isEmpty) {
        final existing = await txn.query(
          'entities',
          columns: ['sync_id'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        final stored = existing.isEmpty
            ? null
            : (existing.first['sync_id'] as String?)?.trim();
        values['sync_id'] = (stored != null && stored.isNotEmpty)
            ? stored
            : SyncIds.newSyncId();
      }
      // Likewise never lose or re-attribute the original creator on edit:
      // keep the stored value when the incoming entity does not carry one.
      if (values['created_by'] == null) {
        final existing = await txn.query(
          'entities',
          columns: ['created_by'],
          where: 'id = ?',
          whereArgs: [id],
          limit: 1,
        );
        values['created_by'] = existing.isEmpty
            ? null
            : existing.first['created_by'];
      }
      await txn.update('entities', values, where: 'id = ?', whereArgs: [id]);
      await _replacePhones(txn, id, entity.allPhones);
      await _activity.log(
        action: 'entity.updated',
        entityId: id,
        description: 'Updated "${entity.displayName}"',
        executor: txn,
      );
    });
    onDataMutated?.call();
  }

  /// Merges [sourceId] into [targetId] without losing history: transactions
  /// (including trashed), templates, recurring rules, reminders, phones and
  /// activity logs move to the target; empty target fields are filled from
  /// the source; the source row is then deleted. Opening balance and type
  /// stay with the target (merging them would double-count). Allocations
  /// reference transactions, so settlements survive untouched.
  Future<void> mergeEntities({
    required int sourceId,
    required int targetId,
  }) async {
    if (sourceId == targetId) {
      throw ArgumentError('Choose a different entity to merge into.');
    }
    final db = await _database.database;
    await db.transaction((txn) async {
      final sourceRows = await txn.query(
        'entities',
        where: 'id = ?',
        whereArgs: [sourceId],
      );
      final targetRows = await txn.query(
        'entities',
        where: 'id = ?',
        whereArgs: [targetId],
      );
      if (sourceRows.isEmpty || targetRows.isEmpty) {
        throw ArgumentError('Entity not found for merging.');
      }
      final source = LedgerEntity.fromMap(sourceRows.first);
      final target = LedgerEntity.fromMap(targetRows.first);

      String? fill(String? current, String? replacement) =>
          (current != null && current.trim().isNotEmpty)
          ? current
          : replacement;
      String? mergedNotes;
      final targetNotes = target.notes?.trim() ?? '';
      final sourceNotes = source.notes?.trim() ?? '';
      if (targetNotes.isEmpty) {
        mergedNotes = source.notes;
      } else if (sourceNotes.isNotEmpty && !targetNotes.contains(sourceNotes)) {
        mergedNotes = '$targetNotes\n---\n$sourceNotes';
      } else {
        mergedNotes = target.notes;
      }

      await txn.update(
        'entities',
        {
          'phone': fill(target.phone, source.phone),
          'email': fill(target.email, source.email),
          'address': fill(target.address, source.address),
          'notes': mergedNotes,
          'group_id': target.groupId ?? source.groupId,
          'credit_limit_paise':
              target.creditLimitPaise ?? source.creditLimitPaise,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [targetId],
      );

      final mergeNow = DateTime.now().toUtc().toIso8601String();
      await txn.rawUpdate(
        'UPDATE transactions SET entity_id = ?, updated_at = ? '
        'WHERE entity_id = ?',
        [targetId, mergeNow, sourceId],
      );
      await txn.rawUpdate(
        'UPDATE transaction_templates SET entity_id = ? WHERE entity_id = ?',
        [targetId, sourceId],
      );
      await txn.rawUpdate(
        'UPDATE recurring_rules SET entity_id = ? WHERE entity_id = ?',
        [targetId, sourceId],
      );
      await txn.rawUpdate(
        'UPDATE reminders SET entity_id = ? WHERE entity_id = ?',
        [targetId, sourceId],
      );
      await txn.rawUpdate(
        'UPDATE activity_logs SET entity_id = ? WHERE entity_id = ?',
        [targetId, sourceId],
      );
      // Move unique phones (INSERT OR IGNORE respects UNIQUE(entity, phone)).
      await txn.rawInsert(
        'INSERT OR IGNORE INTO entity_phones (entity_id, phone, label, position) '
        'SELECT ?, phone, label, position + 1000 FROM entity_phones '
        'WHERE entity_id = ?',
        [targetId, sourceId],
      );

      // The source disappears permanently: remember a tombstone so shared
      // devices delete their copy too (its transactions now point at the
      // target, so the delete is safe there as well).
      if (source.syncId != null) {
        await AppDatabase.recordTombstone(
          txn,
          source.syncId!,
          'entity',
          mergeNow,
        );
      }
      await txn.delete('entities', where: 'id = ?', whereArgs: [sourceId]);
      await _activity.log(
        action: 'entity.merged',
        entityId: targetId,
        description:
            'Merged "${source.displayName}" into "${target.displayName}"',
        executor: txn,
      );
    });
    onDataMutated?.call();
  }

  Future<void> setArchived(int id, bool archived) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.update(
        'entities',
        {
          'is_archived': archived ? 1 : 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await _activity.log(
        action: archived ? 'entity.archived' : 'entity.restored',
        entityId: id,
        description: archived
            ? 'Archived entity #$id (history preserved)'
            : 'Restored entity #$id',
        executor: txn,
      );
    });
    onDataMutated?.call();
  }

  /// Deletes an entity only when it has no transactions. Otherwise the entity
  /// is archived so financial history is never silently destroyed.
  Future<EntityDeleteResult> deleteOrArchive(int id) async {
    final db = await _database.database;
    final result = await db.transaction<EntityDeleteResult>((txn) async {
      final rows = await txn.rawQuery(
        'SELECT COUNT(*) AS c FROM transactions WHERE entity_id = ?',
        [id],
      );
      final count = Sqflite.firstIntValue(rows) ?? 0;
      if (count > 0) {
        await txn.update(
          'entities',
          {
            'is_archived': 1,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        await _activity.log(
          action: 'entity.archived',
          entityId: id,
          description: 'Archived entity #$id; $count transactions preserved',
          executor: txn,
        );
        return EntityDeleteResult.archived;
      }
      final existing = await txn.query(
        'entities',
        columns: ['sync_id'],
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      final deletedSyncId = existing.isEmpty
          ? null
          : (existing.first['sync_id'] as String?)?.trim();
      if (deletedSyncId != null && deletedSyncId.isNotEmpty) {
        await AppDatabase.recordTombstone(
          txn,
          deletedSyncId,
          'entity',
          DateTime.now().toUtc().toIso8601String(),
        );
      }
      await _activity.log(
        action: 'entity.deleted',
        entityId: id,
        description: 'Deleted empty entity #$id',
        executor: txn,
      );
      await txn.delete('entities', where: 'id = ?', whereArgs: [id]);
      return EntityDeleteResult.deleted;
    });
    onDataMutated?.call();
    return result;
  }

  // ------------------------------------------------------------------ phones

  static Future<void> _replacePhones(
    DatabaseExecutor executor,
    int entityId,
    List<String> phones,
  ) async {
    await executor.delete(
      'entity_phones',
      where: 'entity_id = ?',
      whereArgs: [entityId],
    );
    final seen = <String>{};
    var position = 0;
    for (final raw in phones) {
      final clean = raw.trim();
      if (clean.isEmpty || !seen.add(clean)) continue;
      await executor.insert('entity_phones', {
        'entity_id': entityId,
        'phone': clean,
        'position': position++,
      });
    }
  }

  Future<List<String>> phonesForEntity(int entityId) async {
    final db = await _database.database;
    final rows = await db.query(
      'entity_phones',
      columns: ['phone'],
      where: 'entity_id = ?',
      whereArgs: [entityId],
      orderBy: 'position ASC, id ASC',
    );
    return rows
        .map((row) => (row['phone'] as String?)?.trim() ?? '')
        .where((phone) => phone.isNotEmpty)
        .toList(growable: false);
  }

  Future<EntityLedger> _attachPhones(
    EntityLedger ledger,
    DatabaseExecutor db,
  ) async {
    final id = ledger.entity.id;
    if (id == null) return ledger;
    final rows = await db.query(
      'entity_phones',
      columns: ['phone'],
      where: 'entity_id = ?',
      whereArgs: [id],
      orderBy: 'position ASC, id ASC',
    );
    final phones = rows
        .map((row) => (row['phone'] as String?)?.trim() ?? '')
        .where((phone) => phone.isNotEmpty)
        .toList(growable: false);
    return EntityLedger(
      entity: ledger.entity.copyWith(phones: phones),
      totalSentPaise: ledger.totalSentPaise,
      recoverableSentPaise: ledger.recoverableSentPaise,
      totalReceivedPaise: ledger.totalReceivedPaise,
      transactionCount: ledger.transactionCount,
      allocatedRepaymentPaise: ledger.allocatedRepaymentPaise,
      repayableReceivedPaise: ledger.repayableReceivedPaise,
      allocatedPayableRepaymentPaise: ledger.allocatedPayableRepaymentPaise,
      lastTransactionDate: ledger.lastTransactionDate,
    );
  }

  // ------------------------------------------------------------------ groups

  Future<List<EntityGroup>> groups() async {
    final db = await _database.database;
    await AppDatabase.seedEntityGroups(db);
    final rows = await db.query(
      'entity_groups',
      orderBy: 'name COLLATE NOCASE ASC, id ASC',
    );
    return rows.map(EntityGroup.fromMap).toList(growable: false);
  }

  Future<EntityGroup?> groupByName(String name) async {
    final db = await _database.database;
    final rows = await db.query(
      'entity_groups',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [name.trim()],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return EntityGroup.fromMap(rows.first);
  }

  Future<int> createGroup(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Group name cannot be empty.');
    final existing = await groupByName(clean);
    if (existing != null) return existing.id;
    final db = await _database.database;
    final color = 0xFF000000 | (clean.hashCode & 0x00FFFFFF);
    return db.transaction<int>((txn) async {
      final id = await txn.insert('entity_groups', {
        'name': clean,
        'color_value': color,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await _activity.log(
        action: 'entity_group.created',
        description: 'Created entity group "$clean"',
        executor: txn,
      );
      return id;
    });
  }

  /// Built-in bucket for small transactions that do not belong to a specific
  /// person, so users never have to create a contact just to record them.
  /// Created lazily on first use and reused afterwards.
  Future<LedgerEntity> getOrCreateGeneralEntity() async {
    final db = await _database.database;
    final rows = await db.query(
      'entities',
      where: "name = 'General' COLLATE NOCASE AND type = 'person'",
      limit: 1,
    );
    if (rows.isNotEmpty) return LedgerEntity.fromMap(rows.first);
    final now = DateTime.now();
    final id = await create(
      LedgerEntity(
        type: EntityType.person,
        name: 'General',
        notes:
            'Built-in bucket for small transactions that do not belong to '
            'a specific person.',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final ledger = await getLedger(id);
    return ledger?.entity ??
        LedgerEntity(
          id: id,
          type: EntityType.person,
          name: 'General',
          createdAt: now,
          updatedAt: now,
        );
  }

  Future<EntityLedger?> getLedger(int id) async {
    final rows = await _ledgerQuery(extraWhere: 'e.id = ?', args: [id]);
    if (rows.isEmpty) return null;
    final db = await _database.database;
    return _attachPhones(_mapLedger(rows.first), db);
  }

  Future<List<EntityLedger>> getLedgers({
    EntityType? type,
    bool includeArchived = true,
    String? search,
    int? groupId,
  }) async {
    final where = <String>[];
    final args = <Object?>[];
    if (!includeArchived) {
      where.add('e.is_archived = 0');
    }
    if (type != null) {
      where.add('e.type = ?');
      args.add(type.name);
    }
    if (groupId != null) {
      where.add('e.group_id = ?');
      args.add(groupId);
    }
    final trimmed = search?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      where.add(
        '(e.name LIKE ? COLLATE NOCASE OR e.phone LIKE ? '
        'OR e.email LIKE ? COLLATE NOCASE '
        'OR EXISTS (SELECT 1 FROM entity_phones ep '
        'WHERE ep.entity_id = e.id AND ep.phone LIKE ?))',
      );
      final like = '%$trimmed%';
      args.add(like);
      args.add(like);
      args.add(like);
      args.add(like);
    }
    final rows = await _ledgerQuery(
      extraWhere: where.isEmpty ? null : where.join(' AND '),
      args: args,
    );
    final db = await _database.database;
    final result = <EntityLedger>[];
    for (final row in rows) {
      result.add(await _attachPhones(_mapLedger(row), db));
    }
    return result;
  }

  Future<List<EntityLedger>> getAllLedgers() => getLedgers();

  Future<EntityLedger?> findByNameAndType(String name, EntityType type) async {
    final rows = await _ledgerQuery(
      extraWhere: 'e.name = ? COLLATE NOCASE AND e.type = ?',
      args: [name.trim(), type.name],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final db = await _database.database;
    return _attachPhones(_mapLedger(rows.first), db);
  }

  Future<int> transactionCount(int entityId) async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM transactions WHERE entity_id = ?',
      [entityId],
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<Map<EntityType, int>> activeCounts() async {
    final db = await _database.database;
    final rows = await db.rawQuery(
      'SELECT type, COUNT(*) AS c FROM entities '
      'WHERE is_archived = 0 GROUP BY type',
    );
    final result = <EntityType, int>{
      EntityType.person: 0,
      EntityType.business: 0,
    };
    for (final row in rows) {
      result[entityTypeFromDb(row['type'])] = (row['c'] as num?)?.toInt() ?? 0;
    }
    return result;
  }

  Future<List<Map<String, Object?>>> rawEntities() async {
    final db = await _database.database;
    return db.query('entities', orderBy: 'id ASC');
  }

  Future<List<Map<String, Object?>>> rawEntitiesForBackup() => rawEntities();

  Future<List<Map<String, Object?>>> _ledgerQuery({
    String? extraWhere,
    List<Object?> args = const [],
    int? limit,
  }) async {
    final db = await _database.database;
    final whereSql = extraWhere == null ? '' : 'WHERE $extraWhere';
    final limitSql = limit == null ? '' : 'LIMIT $limit';
    return db.rawQuery('''
      SELECT e.*, g.name AS group_name,
        COALESCE(SUM(CASE WHEN t.transaction_type = 'send'
          THEN t.amount_paise ELSE 0 END), 0) AS total_sent_paise,
        COALESCE(SUM(CASE WHEN t.transaction_type = 'send' AND t.is_recoverable = 1
          THEN t.amount_paise ELSE 0 END), 0) AS recoverable_sent_paise,
        COALESCE(SUM(CASE WHEN t.transaction_type = 'receive'
          THEN t.amount_paise ELSE 0 END), 0) AS total_received_paise,
        COALESCE(SUM(CASE WHEN t.transaction_type = 'receive' AND t.is_repayable = 1
          THEN t.amount_paise ELSE 0 END), 0) AS repayable_received_paise,
        COALESCE((
          SELECT SUM(a.allocated_amount_paise)
          FROM receivable_allocations a
          JOIN transactions rt ON rt.id = a.recoverable_transaction_id
            AND rt.deleted_at IS NULL
          JOIN transactions rtx ON rtx.id = a.receive_transaction_id
            AND rtx.deleted_at IS NULL
          WHERE rt.entity_id = e.id
        ), 0) AS allocated_repaid_paise,
        COALESCE((
          SELECT SUM(a.allocated_amount_paise)
          FROM payable_allocations a
          JOIN transactions pt ON pt.id = a.payable_transaction_id
            AND pt.deleted_at IS NULL
          JOIN transactions stx ON stx.id = a.repayment_transaction_id
            AND stx.deleted_at IS NULL
          WHERE pt.entity_id = e.id
        ), 0) AS allocated_payable_repaid_paise,
        COUNT(t.id) AS transaction_count,
        MAX(t.transaction_date) AS last_transaction_date
      FROM entities e
      LEFT JOIN entity_groups g ON g.id = e.group_id
      LEFT JOIN transactions t ON t.entity_id = e.id AND t.deleted_at IS NULL
      $whereSql
      GROUP BY e.id
      ORDER BY e.name COLLATE NOCASE ASC, e.id ASC
      $limitSql
    ''', args);
  }

  EntityLedger _mapLedger(Map<String, Object?> row) {
    final entity = LedgerEntity.fromMap(row);
    final lastDate = (row['last_transaction_date'] as String?)?.trim();
    return EntityLedger(
      entity: entity,
      totalSentPaise: (row['total_sent_paise'] as num?)?.toInt() ?? 0,
      recoverableSentPaise:
          (row['recoverable_sent_paise'] as num?)?.toInt() ?? 0,
      totalReceivedPaise: (row['total_received_paise'] as num?)?.toInt() ?? 0,
      allocatedRepaymentPaise:
          (row['allocated_repaid_paise'] as num?)?.toInt() ?? 0,
      repayableReceivedPaise:
          (row['repayable_received_paise'] as num?)?.toInt() ?? 0,
      allocatedPayableRepaymentPaise:
          (row['allocated_payable_repaid_paise'] as num?)?.toInt() ?? 0,
      transactionCount: (row['transaction_count'] as num?)?.toInt() ?? 0,
      lastTransactionDate: (lastDate == null || lastDate.isEmpty)
          ? null
          : DateTime.tryParse(lastDate),
    );
  }
}
