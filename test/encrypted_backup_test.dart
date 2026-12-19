import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/services/backup_service.dart';
import 'package:namu/core/services/encrypted_backup_service.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_encbackup_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  String hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  group('Primitives', () {
    test('PBKDF2-HMAC-SHA256 matches published vectors', () {
      expect(
        hex(
          EncryptedBackupService.pbkdf2(
            utf8.encode('password'),
            utf8.encode('salt'),
            1,
            32,
          ),
        ),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
      );
      expect(
        hex(
          EncryptedBackupService.pbkdf2(
            utf8.encode('password'),
            utf8.encode('salt'),
            2,
            32,
          ),
        ),
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
      );
    });

    test('ChaCha20 zero keystream matches RFC 8439 vector', () {
      final keystream = EncryptedBackupService.chacha20Crypt(
        List.filled(32, 0),
        List.filled(12, 0),
        List.filled(32, 0),
      );
      expect(
        hex(keystream),
        '76b8e0ada0f13d90405d6ae55386bd28'
        'bdd219b8a08ded1aa836efcc8b770dc7',
      );
    });
  });

  group('Encrypted backup', () {
    test('round-trips, hides plaintext, rejects wrong password/tamper', () {
      final plain = Uint8List.fromList(utf8.encode('secret ledger bytes'));
      final encrypted = EncryptedBackupService.encryptBytes(
        plain,
        'correct horse battery staple',
        iterations: 1000,
        salt: List.filled(16, 7),
        nonce: List.filled(12, 9),
      );
      // NOTE: decryptBytes always uses the production iteration count, so
      // this round-trip uses the default iterations via a fresh encryption.
      final production = EncryptedBackupService.encryptBytes(
        plain,
        'correct horse battery staple',
      );
      expect(
        EncryptedBackupService.decryptBytes(
          production,
          'correct horse battery staple',
        ),
        plain,
      );
      expect(
        () => EncryptedBackupService.decryptBytes(production, 'wrong password'),
        throwsA(isA<BackupException>()),
      );
      final tampered = Uint8List.fromList(production);
      tampered[tampered.length - 1] ^= 1;
      expect(
        () => EncryptedBackupService.decryptBytes(
          tampered,
          'correct horse battery staple',
        ),
        throwsA(isA<BackupException>()),
      );
      expect(encrypted.length, greaterThan(plain.length));
      expect(
        () => EncryptedBackupService.decryptBytes(plain, 'whatever123'),
        throwsA(isA<BackupException>()),
      );
      expect(
        () => EncryptedBackupService.encryptBytes(plain, ''),
        throwsA(isA<BackupException>()),
      );
    });

    test('full backup encrypt/restore preserves the ledger', () async {
      await AppDatabase.instance.deleteDatabaseFile();
      final activity = ActivityLogRepository(AppDatabase.instance);
      final entities = EntityRepository(AppDatabase.instance, activity);
      final transactions = TransactionRepository(
        AppDatabase.instance,
        activity,
      );
      final eid = await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Rahul',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await transactions.create(
        entityId: eid,
        type: TransactionType.send,
        amountPaise: 125000,
        paymentMode: PaymentMode.upi,
        date: now,
        time: '10:00',
      );

      final service = EncryptedBackupService(
        BackupService(AppDatabase.instance),
      );
      final encrypted = await service.createEncryptedBackupBytes(
        'correct horse battery staple',
      );
      // Ciphertext must not contain the plaintext backup marker.
      expect(
        utf8.decode(encrypted, allowMalformed: true),
        isNot(contains('namu-backup')),
      );

      await AppDatabase.instance.deleteDatabaseFile();
      expect(
        () => service.restoreEncryptedBytes(
          encrypted,
          'wrong password',
          makeSafetyBackup: false,
        ),
        throwsA(isA<BackupException>()),
      );
      final result = await service.restoreEncryptedBytes(
        encrypted,
        'correct horse battery staple',
        makeSafetyBackup: false,
      );
      expect(result.entities, 1);
      expect(result.transactions, 1);
      expect(await transactions.count(), 1);
    });
  });
}
