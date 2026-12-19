import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../shared/models/filters.dart';

/// Simple key/value access to the local settings table.
class SettingsRepository {
  SettingsRepository(this._database);

  final AppDatabase _database;

  Future<Map<String, String>> loadAll() async {
    final db = await _database.database;
    final rows = await db.query('settings');
    return {
      for (final row in rows)
        (row['setting_key'] as String): (row['setting_value'] as String),
    };
  }

  Future<String?> get(String key) async {
    final db = await _database.database;
    final rows = await db.query(
      'settings',
      columns: ['setting_value'],
      where: 'setting_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['setting_value'] as String?;
  }

  Future<void> set(String key, String value) async {
    final db = await _database.database;
    await db.insert('settings', {
      'setting_key': key,
      'setting_value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> setMany(Map<String, String> values) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      for (final entry in values.entries) {
        await txn.insert('settings', {
          'setting_key': entry.key,
          'setting_value': entry.value,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<Map<String, String>> loadForBackup() => loadAll();

  Future<String> themeMode() async =>
      await get(AppConstants.settingThemeMode) ?? 'system';

  Future<bool> notificationsEnabled() async =>
      (await get(AppConstants.settingNotifications)) == '1';

  Future<void> setThemeMode(String value) =>
      set(AppConstants.settingThemeMode, value);

  Future<void> setNotificationsEnabled(bool value) =>
      set(AppConstants.settingNotifications, value ? '1' : '0');

  Future<bool> autoLocalBackupEnabled() async =>
      (await get(AppConstants.settingAutoLocalBackup)) == '1';

  Future<void> setAutoLocalBackupEnabled(bool value) =>
      set(AppConstants.settingAutoLocalBackup, value ? '1' : '0');

  Future<void> setLanguage(String code) =>
      set(AppConstants.settingLanguage, code);

  Future<void> setProfileName(String value) =>
      set(AppConstants.settingProfileName, value);

  /// Saved report filters, stored as one JSON settings value. Corrupt or
  /// missing data simply yields an empty list.
  Future<List<SavedReportFilter>> savedReportFilters() async {
    final raw = await get(AppConstants.settingSavedReportFilters);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (item) => SavedReportFilter.fromMap(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ),
          )
          .where((saved) => saved.name.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveSavedReportFilters(List<SavedReportFilter> filters) async {
    await set(
      AppConstants.settingSavedReportFilters,
      jsonEncode(filters.map((f) => f.toMap()).toList()),
    );
  }

  /// Adds or replaces (case-insensitively) a saved filter by name.
  Future<void> addSavedReportFilter(String name, ReportFilter filter) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final existing = await savedReportFilters();
    final updated = [
      for (final saved in existing)
        if (saved.name.toLowerCase() != clean.toLowerCase()) saved,
      SavedReportFilter(name: clean, filter: filter),
    ];
    await saveSavedReportFilters(updated);
  }

  Future<void> deleteSavedReportFilter(String name) async {
    final existing = await savedReportFilters();
    await saveSavedReportFilters([
      for (final saved in existing)
        if (saved.name.toLowerCase() != name.trim().toLowerCase()) saved,
    ]);
  }

  Future<List<Map<String, Object?>>> rawSettings() async {
    final db = await _database.database;
    return db.query('settings', orderBy: 'id ASC');
  }
}
