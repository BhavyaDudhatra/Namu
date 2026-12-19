import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/entities/data/entity_repository.dart';
import '../../features/reports/data/overdue_repository.dart';
import '../../features/activity/data/activity_log_repository.dart';
import '../../features/transactions/data/settlement_repository.dart';
import '../database/app_database.dart';

/// Publishes headline figures for the Android home-screen widget.
///
/// Dart writes a small JSON snapshot into app-private documents storage;
/// the native widget reads the same file, so no IPC serialization of the
/// ledger itself is needed. Updates are best-effort: any failure is ignored.
class WidgetService {
  WidgetService._();

  static const String _channelName = 'namu/widget';
  static const String stateFileName = 'namu_widget.json';
  static const MethodChannel _channel = MethodChannel(_channelName);

  /// Pure encoder kept separate for regression tests.
  static String encodeWidgetState({
    required int netPaise,
    required int receivablePaise,
    required int payablePaise,
    required int overduePaise,
    required DateTime updatedAt,
  }) {
    return jsonEncode({
      'netPaise': netPaise,
      'receivablePaise': receivablePaise,
      'payablePaise': payablePaise,
      'overduePaise': overduePaise,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    });
  }

  /// Recomputes headline figures from the open book and asks the platform
  /// widget to re-render. Safe to call at startup and on resume.
  static Future<void> updateWidgetIfPossible() async {
    try {
      final db = AppDatabase.instance;
      final activity = ActivityLogRepository(db);
      final entities = EntityRepository(db, activity);
      final settlement = SettlementRepository(db, activity);
      final ledgers = await entities.getLedgers(includeArchived: true);
      var net = 0;
      var receivable = 0;
      var payable = 0;
      for (final ledger in ledgers) {
        net += ledger.outstandingPaise;
        receivable += ledger.recoverablePrincipalOutstandingPaise;
        payable += ledger.payableOutstandingPaise;
      }
      final summary = await OverdueRepository(db, settlement).summary();
      final docs = await getApplicationDocumentsDirectory();
      final file = File(p.join(docs.path, stateFileName));
      await file.writeAsString(
        encodeWidgetState(
          netPaise: net,
          receivablePaise: receivable,
          payablePaise: payable,
          overduePaise: summary.totalOverduePaise,
          updatedAt: DateTime.now(),
        ),
        flush: true,
      );
      try {
        await _channel.invokeMethod<void>('updateWidgets');
      } on MissingPluginException {
        // Non-Android or widget not yet supported: snapshot is still saved.
      }
    } catch (_) {
      // Widget freshness must never break the app.
    }
  }
}
