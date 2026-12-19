/// Global, immutable application constants.
///
/// NAMU is an offline-first application. Everything here is intentionally
/// local to the device: there are no server URLs, API keys or remote ids.
class AppConstants {
  AppConstants._();

  static const String appName = 'NAMU';
  static const String appTagline = 'Your personal & business ledger';
  static const String appVersion = '1.0.0';
  static const int appBuild = 1;

  /// SQLite database file name and schema version.
  static const String databaseName = 'namu.db';
  static const int databaseVersion = 16;

  /// Documented backup format identifiers.
  static const String backupFormat = 'namu-backup';
  static const int backupFormatVersion = 1;
  static const String backupExtension = 'namu.zip';

  /// Fixed currency (the product currently targets INR only).
  static const String currencyCode = 'INR';
  static const String currencySymbol = '\u20B9';
  static const String locale = 'en_IN';

  /// App-private folder names (relative to the application documents dir).
  static const String attachmentsFolder = 'attachments';
  static const String backupsFolder = 'backups';
  static const String exportsFolder = 'exports';

  /// Secure storage keys (never stored in SQLite).
  static const String pinEnabledKey = 'namu.pin.enabled';
  static const String pinProfilesKey = 'namu.pin.profiles';
  static const String pinSaltKey = 'namu.pin.salt';
  static const String pinHashKey = 'namu.pin.hash';

  /// Keys used in the `settings` table.
  static const String settingThemeMode = 'theme_mode';
  static const String settingNotifications = 'notifications_enabled';
  static const String settingProfileName = 'profile_name';
  static const String settingBiometric = 'biometric_enabled';
  static const String settingLastBackupAt = 'last_backup_at';
  static const String settingReminderTime = 'reminder_time';
  static const String settingOnboardingDone = 'onboarding_done';
  static const String settingSavedReportFilters = 'saved_report_filters';
  static const String settingAutoLocalBackup = 'auto_local_backup';
  static const String settingLockTimeoutMinutes = 'lock_timeout_minutes';
  static const String settingActivePinProfile = 'active_pin_profile';
  static const String settingLanguage = 'language';
  static const String settingCurrencyRates = 'currency_rates';

  /// Live shared-book sync keys (per-book settings; only the currently open
  /// book's Wallet ID is stored here — see the sync feature).
  static const String settingSyncWalletId = 'sync_wallet_id';
  static const String settingSyncEnabled = 'sync_enabled';
  static const String settingSyncSalt = 'sync_salt';
  static const String settingSyncLastSyncedAt = 'sync_last_synced_at';

  /// The local user's display name inside one virtual book, asked when the
  /// book is created or joined. Stamped onto transactions created in that
  /// book (`created_by`) so everyone sharing the book sees who added each
  /// entry. Stored per book database; absent in personal books.
  static const String settingVirtualMemberName = 'virtual_member_name';

  /// Secure-storage key prefix for shared-book passwords (one per Wallet ID).
  static const String syncPasswordKeyPrefix = 'namu.sync.password.';

  /// Default local reminder notification time.
  static const String defaultReminderTime = '09:00';

  static const int defaultPinLength = 4;
  static const int minPinLength = 4;
  static const int maxPinLength = 6;

  static const int recentTransactionCount = 5;
  static const int chartMonthCount = 6;
  static const int activityDayCount = 14;

  /// Safety ceiling for a single amount entry: Rs. 99,99,99,999.99 (in paise).
  static const int maxAmountPaise = 999999999999;

  static const List<String> monthShortNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
}
