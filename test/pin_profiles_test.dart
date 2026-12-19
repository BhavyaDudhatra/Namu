import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/constants/app_constants.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/security_service.dart';
import 'package:namu/features/settings/data/settings_repository.dart';
import 'package:namu/shared/models/app_settings.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final store = <String, String>{};

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_pinprofiles_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = (call.arguments as Map?) ?? const {};
          final key = args['key'] as String?;
          switch (call.method) {
            case 'read':
              return store[key];
            case 'write':
              store[key!] = args['value'] as String;
              return null;
            case 'delete':
              store.remove(key);
              return null;
            case 'deleteAll':
              store.clear();
              return null;
            default:
              return null;
          }
        });
  });

  setUp(() async {
    store.clear();
    await AppDatabase.instance.deleteDatabaseFile();
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await tempDir.delete(recursive: true);
  });

  List<int> legacyDerive(String pin, List<int> salt) {
    var value = <int>[...utf8.encode(pin), ...salt];
    for (var i = 0; i < 20000; i++) {
      value = sha256.convert([...value, ...salt]).bytes;
    }
    return value;
  }

  group('Multiple PIN profiles', () {
    test('legacy single PIN migrates to a Default profile', () async {
      final salt = List<int>.generate(16, (i) => i + 1);
      store[AppConstants.pinEnabledKey] = '1';
      store[AppConstants.pinSaltKey] = base64Encode(salt);
      store[AppConstants.pinHashKey] = base64Encode(legacyDerive('1234', salt));

      final service = SecurityService.instance;
      final profiles = await service.profiles();
      expect(profiles, hasLength(1));
      expect(profiles.single.name, 'Default');
      expect(await service.isPinEnabled(), isTrue);
      expect(await service.verifyPin('1234'), isTrue);
      expect(await service.verifyPin('9999'), isFalse);
    });

    test('add, verify by profile, rename, remove', () async {
      final service = SecurityService.instance;
      await service.setPin('1111');
      await service.addProfile('Wife', '2222');
      await service.addProfile('Brother', '3333');

      expect(await service.profiles(), hasLength(3));
      final wife = await service.verifyPinProfile('2222');
      expect(wife?.name, 'Wife');
      expect(service.activeProfileId, wife!.id);
      expect(await service.verifyPin('0000'), isFalse);

      await service.renameProfile(wife.id, 'Partner');
      expect(
        (await service.profiles()).map((p) => p.name),
        contains('Partner'),
      );

      await service.removeProfile(wife.id);
      expect(await service.verifyPin('2222'), isFalse);
      expect(await service.verifyPin('1111'), isTrue);
    });

    test('removing the last profile disables the PIN', () async {
      final service = SecurityService.instance;
      await service.setPin('1234');
      final only = (await service.profiles()).single;
      await service.removeProfile(only.id);
      expect(await service.profiles(), isEmpty);
      expect(await service.isPinEnabled(), isFalse);
      expect(await service.verifyPin('1234'), isFalse);
    });

    test('setPin changes only the active profile', () async {
      final service = SecurityService.instance;
      await service.setPin('1111');
      await service.addProfile('Son', '2222');
      await service.verifyPin('2222'); // activates Son
      await service.setPin('9999');
      expect(await service.verifyPin('9999'), isTrue);
      expect(await service.verifyPin('2222'), isFalse);
      expect(await service.verifyPin('1111'), isTrue);
    });
  });

  group('Lock timeout setting', () {
    test('persists minutes and defaults to immediate', () async {
      final settings = SettingsRepository(AppDatabase.instance);
      expect(const AppSettings().lockTimeoutMinutes, 0);
      await settings.set(AppConstants.settingLockTimeoutMinutes, '15');
      final raw = await settings.get(AppConstants.settingLockTimeoutMinutes);
      expect(int.tryParse(raw ?? ''), 15);
      expect(
        const AppSettings().copyWith(lockTimeoutMinutes: 5).lockTimeoutMinutes,
        5,
      );
    });
  });
}
