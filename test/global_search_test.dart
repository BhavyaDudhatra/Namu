import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/search/data/global_search_repository.dart';
import 'package:namu/features/transactions/data/template_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late TemplateRepository templates;
  late GlobalSearchRepository search;
  final now = DateTime(2025, 3, 10, 12);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_globalsearch_');
    await databaseFactory.setDatabasesPath(tempDir.path);
  });

  setUp(() async {
    await AppDatabase.instance.deleteDatabaseFile();
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    templates = TemplateRepository(
      AppDatabase.instance,
      transactions,
      activity,
    );
    search = GlobalSearchRepository(entities, transactions, templates);
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await tempDir.delete(recursive: true);
  });

  late int rahulId;
  late int loanId;
  late int borrowId;

  Future<void> seed() async {
    rahulId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Rahul Sharma',
        phone: '9876501234',
        email: 'rahul@example.com',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await entities.create(
      LedgerEntity(
        type: EntityType.business,
        name: 'Meera Traders',
        phone: '9000000000',
        createdAt: now,
        updatedAt: now,
      ),
    );
    loanId = await transactions.create(
      entityId: rahulId,
      type: TransactionType.send,
      amountPaise: 100000,
      paymentMode: PaymentMode.upi,
      date: DateTime(2025, 3, 5),
      time: '10:00',
      description: 'Loan for rent',
      location: 'Pune',
    );
    borrowId = await transactions.create(
      entityId: rahulId,
      type: TransactionType.receive,
      amountPaise: 300000,
      paymentMode: PaymentMode.upi,
      date: DateTime(2025, 3, 6),
      time: '11:00',
      description: 'Borrowed funds',
      isRepayable: true,
    );
    await templates.create(
      name: 'Monthly rent',
      entityId: rahulId,
      type: TransactionType.send,
      amountPaise: 1200000,
      paymentModeKey: 'upi',
      description: 'Rent payment',
    );
  }

  group('Global search', () {
    test('empty and nonsense queries return no hits', () async {
      await seed();
      expect((await search.search('')).isEmpty, isTrue);
      expect((await search.search('   ')).isEmpty, isTrue);
      final none = await search.search('zzzznomatch');
      expect(none.isEmpty, isTrue);
      expect(none.totalCount, 0);
    });

    test('finds entities by name, phone and email', () async {
      await seed();
      final byEmail = await search.search('rahul@example');
      expect(byEmail.entities.map((e) => e.entity.id), [rahulId]);

      final byPhone = await search.search('98765');
      expect(byPhone.entities.map((e) => e.entity.id), [rahulId]);

      final byName = await search.search('meera');
      expect(byName.entities.single.entity.name, 'Meera Traders');
    });

    test(
      'finds transactions by notes, amount, date and payment mode',
      () async {
        await seed();

        final byNote = await search.search('loan for rent');
        expect(byNote.transactions.map((t) => t.id), [loanId]);
        expect(byNote.entities, isEmpty);

        final byAmount = await search.search('1000');
        expect(byAmount.transactions.map((t) => t.id), contains(loanId));

        final byDate = await search.search('05-03-2025');
        expect(byDate.transactions.map((t) => t.id), [loanId]);

        final byMode = await search.search('upi');
        expect(
          byMode.transactions.map((t) => t.id),
          containsAll([loanId, borrowId]),
        );

        final byObligation = await search.search('borrowed payable');
        expect(byObligation.transactions.map((t) => t.id), [borrowId]);

        final byEntity = await search.search('Rahul');
        expect(
          byEntity.transactions.map((t) => t.id),
          containsAll([loanId, borrowId]),
        );
      },
    );

    test('finds templates without mixing them into transactions', () async {
      await seed();
      final results = await search.search('monthly rent');
      expect(results.templates.single.name, 'Monthly rent');
      expect(results.templates.single.amountPaise, 1200000);
      expect(
        results.transactions.map((t) => t.description),
        isNot(contains('Rent payment')),
      );
    });
  });
}
