import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/l10n/app_strings.dart';

enum ThemePreference { system, light, dark }

extension ThemePreferenceX on ThemePreference {
  String get label => switch (this) {
    ThemePreference.system => 'System default',
    ThemePreference.light => 'Light',
    ThemePreference.dark => 'Dark',
  };

  ThemeMode get themeMode => switch (this) {
    ThemePreference.system => ThemeMode.system,
    ThemePreference.light => ThemeMode.light,
    ThemePreference.dark => ThemeMode.dark,
  };

  IconData get icon => switch (this) {
    ThemePreference.system => Icons.brightness_auto_rounded,
    ThemePreference.light => Icons.light_mode_rounded,
    ThemePreference.dark => Icons.dark_mode_rounded,
  };
}

ThemePreference themePreferenceFromDb(Object? value) {
  return ThemePreference.values.firstWhere(
    (mode) => mode.name == value,
    orElse: () => ThemePreference.system,
  );
}

/// Resolved application settings. Security flags are derived from secure
/// storage so they can never be restored inconsistently from a database backup.
class AppSettings {
  const AppSettings({
    this.theme = ThemePreference.system,
    this.notificationsEnabled = true,
    this.profileName = '',
    this.pinEnabled = false,
    this.biometricEnabled = false,
    this.reminderTime = AppConstants.defaultReminderTime,
    this.lastBackupAt,
    this.autoLocalBackupEnabled = false,
    this.language = AppLanguage.en,
  });

  final ThemePreference theme;
  final bool notificationsEnabled;
  final String profileName;
  final bool pinEnabled;
  final bool biometricEnabled;
  final String reminderTime;
  final DateTime? lastBackupAt;
  final bool autoLocalBackupEnabled;
  final AppLanguage language;

  AppSettings copyWith({
    ThemePreference? theme,
    bool? notificationsEnabled,
    String? profileName,
    bool? pinEnabled,
    bool? biometricEnabled,
    String? reminderTime,
    DateTime? lastBackupAt,
    bool? autoLocalBackupEnabled,
    AppLanguage? language,
  }) {
    return AppSettings(
      theme: theme ?? this.theme,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      profileName: profileName ?? this.profileName,
      pinEnabled: pinEnabled ?? this.pinEnabled,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      reminderTime: reminderTime ?? this.reminderTime,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      autoLocalBackupEnabled:
          autoLocalBackupEnabled ?? this.autoLocalBackupEnabled,
      language: language ?? this.language,
    );
  }
}
