import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_general_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  group('General entity (quick small transactions)', () {
    test('is created lazily once and reused', () async {
      final first = await entities.getOrCreateGeneralEntity();
      final second = await entities.getOrCreateGeneralEntity();
      expect(first.id, second.id);
      expect(first.name, 'General');
      final ledgers = await entities.getLedgers();
      expect(ledgers.where((l) => l.entity.name == 'General'), hasLength(1));
    });

    test(
      'small transactions record against it without a new contact',
      () async {
        final general = await entities.getOrCreateGeneralEntity();
        await transactions.create(
          entityId: general.id!,
          type: TransactionType.send,
          amountPaise: 5000,
          paymentMode: PaymentMode.cash,
          date: now,
          time: '09:00',
          description: 'Tea',
          isRecoverable: false,
        );
        final ledger = await entities.getLedger(general.id!);
        expect(ledger!.transactionCount, 1);
        expect(ledger.totalSentPaise, 5000);
        // Non-recoverable small spends do not create receivables.
        expect(ledger.recoverableOutstandingPaise, 0);
      },
    );
  });
}
