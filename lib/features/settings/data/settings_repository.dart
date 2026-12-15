import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';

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

  Future<void> setProfileName(String value) =>
      set(AppConstants.settingProfileName, value);

  Future<List<Map<String, Object?>>> rawSettings() async {
    final db = await _database.database;
    return db.query('settings', orderBy: 'id ASC');
  }
}
