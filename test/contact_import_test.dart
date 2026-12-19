import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/contact_picker_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/contact_import_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_contact_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('namu/contacts'), null);
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('Device contacts', () {
    test('parses, deduplicates and sorts local contact data', () {
      final result = ContactPickerService.parseResult({
        'granted': true,
        'contacts': [
          {'name': 'Zoya', 'phone': ' 99 ', 'email': ''},
          {'name': 'Asha', 'phone': '88', 'email': 'asha@example.com'},
          {'name': 'Zoya', 'phone': '99', 'email': null},
          {'name': ' ', 'phone': '77'},
          {'name': 42, 'phone': '66'},
        ],
      });

      expect(result.granted, isTrue);
      expect(result.message, isNull);
      expect(result.contacts.map((contact) => contact.displayName), [
        'Asha',
        'Zoya',
      ]);
      expect(result.contacts.last.phone, '99');
    });

    test(
      'uses only the local platform channel and reports unsupported platforms',
      () async {
        const channel = MethodChannel('namu/contacts');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              expect(call.method, 'queryContacts');
              return {
                'granted': true,
                'contacts': [
                  {'name': 'Ravi', 'phone': '123'},
                ],
              };
            });

        final service = ContactPickerService();
        final result = await service.readContacts();
        expect(result.granted, isTrue);
        expect(result.contacts.single.displayName, 'Ravi');

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              channel,
              (call) async => throw MissingPluginException(),
            );
        final unsupported = await service.readContacts();
        expect(unsupported.granted, isFalse);
        expect(unsupported.contacts, isEmpty);
        expect(unsupported.message, contains('Android build'));
      },
    );

    test(
      'imports selected contacts without duplicating existing entities',
      () async {
        await AppDatabase.instance.deleteDatabaseFile();
        final activity = ActivityLogRepository(AppDatabase.instance);
        final entities = EntityRepository(AppDatabase.instance, activity);
        final importer = ContactImportRepository(entities);

        await entities.create(
          LedgerEntity(
            type: EntityType.person,
            name: 'Asha',
            createdAt: DateTime(2025, 1, 1),
            updatedAt: DateTime(2025, 1, 1),
          ),
        );

        final outcome = await importer.import([
          const DeviceContact(name: 'Asha', phone: '999'),
          const DeviceContact(
            name: 'Meera',
            phone: '123',
            email: 'meera@example.com',
          ),
          const DeviceContact(name: 'Meera', phone: '456'),
          const DeviceContact(name: '  '),
        ], type: EntityType.person);

        expect(outcome.created, 1);
        expect(outcome.skipped, 3);
        final ledger = await entities.findByNameAndType(
          'Meera',
          EntityType.person,
        );
        expect(ledger, isNotNull);
        expect(ledger!.entity.phone, '123');
        expect(ledger.entity.email, 'meera@example.com');
        expect(ledger.entity.openingBalancePaise, 0);
        expect(ledger.entity.creditLimitPaise, isNull);

        final second = await importer.import(const [
          DeviceContact(name: 'Meera', phone: '999'),
        ], type: EntityType.person);
        expect(second.created, 0);
        expect(second.skipped, 1);
        expect(await entities.getAllLedgers(), hasLength(2));
      },
    );
  });
}
