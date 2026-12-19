/// App languages supported by NAMU's interface chrome (navigation, screen
/// titles and primary actions). Domain content such as notes stays as the
/// user typed it.
enum AppLanguage {
  en('English', 'English'),
  hi('हिन्दी', 'Hindi'),
  gu('ગુજરાતી', 'Gujarati');

  const AppLanguage(this.nativeName, this.englishName);

  /// Name shown in the language picker (in the language itself).
  final String nativeName;

  /// English name, for clarity in dialogs.
  final String englishName;

  static AppLanguage fromCode(Object? code) {
    for (final language in AppLanguage.values) {
      if (language.name == code) return language;
    }
    return AppLanguage.en;
  }
}

/// UI strings for the current [AppLanguage]. Kept deliberately small and
/// typed so missing translations are compile-time visible at call sites
/// that opt in; untranslated screens remain in English.
class AppStrings {
  const AppStrings({
    required this.language,
    required this.home,
    required this.entities,
    required this.transactions,
    required this.reports,
    required this.settings,
    required this.search,
    required this.addEntry,
    required this.addEntity,
    required this.languageLabel,
  });

  final AppLanguage language;
  final String home;
  final String entities;
  final String transactions;
  final String reports;
  final String settings;
  final String search;
  final String addEntry;
  final String addEntity;
  final String languageLabel;

  static const AppStrings english = AppStrings(
    language: AppLanguage.en,
    home: 'Home',
    entities: 'Entities',
    transactions: 'Transactions',
    reports: 'Reports',
    settings: 'Settings',
    search: 'Search',
    addEntry: 'Add entry',
    addEntity: 'Add entity',
    languageLabel: 'Language',
  );

  static const AppStrings hindi = AppStrings(
    language: AppLanguage.hi,
    home: 'होम',
    entities: 'एंटिटी',
    transactions: 'लेनदेन',
    reports: 'रिपोर्ट',
    settings: 'सेटिंग्स',
    search: 'खोजें',
    addEntry: 'एंट्री जोड़ें',
    addEntity: 'एंटिटी जोड़ें',
    languageLabel: 'भाषा',
  );

  static const AppStrings gujarati = AppStrings(
    language: AppLanguage.gu,
    home: 'હોમ',
    entities: 'એન્ટિટી',
    transactions: 'વ્યવહાર',
    reports: 'રિપોર્ટ',
    settings: 'સેટિંગ્સ',
    search: 'શોધો',
    addEntry: 'એન્ટ્રી ઉમેરો',
    addEntity: 'એન્ટિટી ઉમેરો',
    languageLabel: 'ભાષા',
  );

  static AppStrings of(AppLanguage? language) => switch (language) {
    AppLanguage.hi => hindi,
    AppLanguage.gu => gujarati,
    _ => english,
  };
}
