import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/l10n/app_strings.dart';
import 'package:namu/features/settings/data/settings_repository.dart';
import 'package:namu/shared/models/app_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late SettingsRepository settings;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_l10n_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    settings = SettingsRepository(AppDatabase.instance);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('AppStrings', () {
    test('Hindi and Gujarati chrome strings are present and distinct', () {
      final en = AppStrings.of(AppLanguage.en);
      final hi = AppStrings.of(AppLanguage.hi);
      final gu = AppStrings.of(AppLanguage.gu);

      expect(en.home, 'Home');
      expect(en.transactions, 'Transactions');
      for (final strings in [hi, gu]) {
        expect(strings.home, isNotEmpty);
        expect(strings.entities, isNotEmpty);
        expect(strings.transactions, isNotEmpty);
        expect(strings.reports, isNotEmpty);
        expect(strings.settings, isNotEmpty);
        expect(strings.search, isNotEmpty);
        expect(strings.addEntry, isNotEmpty);
        expect(strings.addEntity, isNotEmpty);
        expect(strings.home, isNot(en.home));
      }
      expect(hi.home, isNot(gu.home));
      expect(AppStrings.of(null), AppStrings.english);
    });

    test('unknown codes fall back to English', () {
      expect(AppLanguage.fromCode('hi'), AppLanguage.hi);
      expect(AppLanguage.fromCode('gu'), AppLanguage.gu);
      expect(AppLanguage.fromCode('fr'), AppLanguage.en);
      expect(AppLanguage.fromCode(null), AppLanguage.en);
    });
  });

  group('Language setting', () {
    test('persists code and AppSettings carries it', () async {
      await settings.setLanguage(AppLanguage.gu.name);
      expect(await settings.get(AppConstants.settingLanguage), 'gu');
      expect(
        AppLanguage.fromCode(await settings.get(AppConstants.settingLanguage)),
        AppLanguage.gu,
      );

      const base = AppSettings();
      expect(base.language, AppLanguage.en);
      expect(base.copyWith(language: AppLanguage.hi).language, AppLanguage.hi);
    });
  });
}
