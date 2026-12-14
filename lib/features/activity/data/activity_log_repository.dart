import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';

/// Append-only audit trail. Never mutated or deleted during normal use.
class ActivityLogRepository {
  ActivityLogRepository(this._database);

  final AppDatabase _database;

  Future<void> log({
    required String action,
    int? entityId,
    int? transactionId,
    String? description,
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await _database.database;
    await db.insert('activity_logs', {
      'action': action,
      'entity_id': entityId,
      'transaction_id': transactionId,
      'description': description,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> recent({int limit = 100}) async {
    final db = await _database.database;
    return db.query(
      'activity_logs',
      orderBy: 'timestamp DESC, id DESC',
      limit: limit,
    );
  }
}
