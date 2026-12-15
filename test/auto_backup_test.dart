import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/features/settings/data/settings_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late SettingsRepository settings;
  late BackupService backup;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_autobackup_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    settings = SettingsRepository(AppDatabase.instance);
    backup = BackupService(AppDatabase.instance);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Scheduled local backup', () {
    test('due logic: never backed up or at least a week old', () {
      expect(BackupService.autoBackupDue(null, now), isTrue);
      expect(
        BackupService.autoBackupDue(now.subtract(const Duration(days: 6)), now),
        isFalse,
      );
      expect(
        BackupService.autoBackupDue(now.subtract(const Duration(days: 7)), now),
        isTrue,
      );
      expect(
        BackupService.autoBackupDue(
          now.subtract(const Duration(days: 30)),
          now,
        ),
        isTrue,
      );
      expect(
        BackupService.autoBackupDue(now.add(const Duration(days: 1)), now),
        isFalse,
      );
    });

    test('toggle persists in settings', () async {
      expect(await settings.autoLocalBackupEnabled(), isFalse);
      await settings.setAutoLocalBackupEnabled(true);
      expect(await settings.autoLocalBackupEnabled(), isTrue);
      await settings.setAutoLocalBackupEnabled(false);
      expect(await settings.autoLocalBackupEnabled(), isFalse);
    });

    test('disabled or not-due runs create nothing', () async {
      expect(
        await backup.createAutoBackupIfDue(enabled: false, now: now),
        isNull,
      );
      expect(
        await backup.createAutoBackupIfDue(
          enabled: true,
          lastBackupAt: now.subtract(const Duration(days: 1)),
          now: now,
        ),
        isNull,
      );
    });
  });
}
