import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/constants/app_constants.dart';
import 'core/database/app_database.dart';
import 'core/services/backup_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/security_service.dart';
import 'features/books/data/books_repository.dart';
import 'features/settings/data/settings_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Everything runs locally: open the on-device database and initialize the
  // local notification + secure-storage services before the first frame so the
  // UI never shows a half-ready ledger.
  // Open the last-active book (the default book reuses the original file).
  try {
    final active = await BooksRepository().activeBook();
    await AppDatabase.instance.switchToBookFile(active.fileName);
  } catch (_) {
    await AppDatabase.instance.initialize();
  }
  await NotificationService.instance.initialize();
  await SecurityService.instance.initialize();

  // Best-effort scheduled local backup: never blocks or breaks startup.
  unawaited(_maybeRunAutoBackup());

  runApp(const ProviderScope(child: NamuApp()));
}

Future<void> _maybeRunAutoBackup() async {
  try {
    final settings = SettingsRepository(AppDatabase.instance);
    if (!await settings.autoLocalBackupEnabled()) return;
    final lastRaw = await settings.get(AppConstants.settingLastBackupAt);
    await BackupService(AppDatabase.instance).createAutoBackupIfDue(
      enabled: true,
      lastBackupAt: DateTime.tryParse(lastRaw ?? ''),
    );
  } catch (_) {
    // A failed automatic backup must never surface as a startup failure.
  }
}
