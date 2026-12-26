import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namu/core/database/app_database.dart';
import 'package:namu/core/utils/book_key.dart';
import 'package:namu/core/utils/sync_ids.dart';
import 'package:namu/features/activity/data/activity_log_repository.dart';
import 'package:namu/features/books/data/books_repository.dart';
import 'package:namu/features/dashboard/data/quick_spend_repository.dart';
import 'package:namu/features/entities/data/entity_repository.dart';
import 'package:namu/features/settings/data/settings_repository.dart';
import 'package:namu/features/sync/data/firestore_sync_backend.dart';
import 'package:namu/features/sync/data/shared_book_service.dart';
import 'package:namu/features/sync/data/sync_backend.dart';
import 'package:namu/features/sync/data/sync_crypto.dart';
import 'package:namu/features/transactions/data/organization_repository.dart';
import 'package:namu/features/transactions/data/transaction_repository.dart';
import 'package:namu/shared/models/book.dart';
import 'package:namu/shared/models/enums.dart';
import 'package:namu/shared/models/filters.dart';
import 'package:namu/shared/models/ledger_entity.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// In-memory [SyncBackend]: the "server" both fake phones share.
class FakeSyncBackend implements SyncBackend {
  final Map<String, RemoteBookMeta> metas = {};
  final Map<String, RemoteRecord> store = {};
  final Map<String, String> _wallets = {};
  bool ready = true;

  final StreamController<List<RemoteRecord>> _changes =
      StreamController<List<RemoteRecord>>.broadcast();

  /// Simulates a server-side change waking live listeners with its records.
  void emitChange([List<RemoteRecord> records = const []]) =>
      _changes.add(records);

  /// Simulates the listener stream failing (network drop, token expiry…).
  void emitError() => _changes.addError(StateError('stream dropped'));

  @override
  Stream<List<RemoteRecord>> watchRecords(String walletId, String kind) =>
      _changes.stream;

  @override
  Future<bool> ensureReady() async => ready;

  @override
  Future<RemoteBookMeta?> fetchMeta(String walletId) async => metas[walletId];

  @override
  Future<void> saveMeta(RemoteBookMeta meta) async {
    metas[meta.walletId] = meta;
  }

  @override
  Future<List<RemoteRecord>> fetchRecords(String walletId, String kind) async {
    return store.values
        .where((r) => r.kind == kind && _wallets[r.syncId] == walletId)
        .toList();
  }

  @override
  Future<void> upsertRecords(
    String walletId,
    List<RemoteRecord> records,
  ) async {
    for (final record in records) {
      store[record.syncId] = record;
      _wallets[record.syncId] = walletId;
    }
  }
}

void main() {
  late Directory tempDir;
  late ActivityLogRepository activity;
  late EntityRepository entities;
  late TransactionRepository transactions;
  late OrganizationRepository organization;

  // Two "phones": separate registries (and therefore separate book files),
  // like two real installs. The registry file name distinguishes them.
  late BooksRepository booksA;
  late BooksRepository booksB;
  late FakeSyncBackend backend;
  final now = DateTime(2025, 3, 10, 12);

  SharedBookService makeService(
    Map<String, String> secrets,
    BooksRepository books,
  ) => SharedBookService(
    database: AppDatabase.instance,
    settings: SettingsRepository(AppDatabase.instance),
    entities: entities,
    transactions: transactions,
    organization: organization,
    books: books,
    backend: backend,
    readSecret: (key) async => secrets[key],
    writeSecret: (key, value) async => secrets[key] = value,
    deleteSecret: (key) async => secrets.remove(key),
  );

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('namu_shared_sync_');
    await databaseFactory.setDatabasesPath(tempDir.path);
    booksA = BooksRepository(registryFileName: 'phone_a_books.db');
    booksB = BooksRepository(registryFileName: 'phone_b_books.db');
  });

  setUp(() async {
    activity = ActivityLogRepository(AppDatabase.instance);
    entities = EntityRepository(AppDatabase.instance, activity);
    transactions = TransactionRepository(AppDatabase.instance, activity);
    organization = OrganizationRepository(AppDatabase.instance, activity);
    backend = FakeSyncBackend();
    await booksA.clearRegistryForTesting();
    await booksB.clearRegistryForTesting();
    final aBook = await booksA.ensureDefaultBook();
    await booksA.switchTo(aBook);
    await AppDatabase.instance.clearAllData();
  });

  tearDown(() async {
    await AppDatabase.instance.close();
  });

  tearDownAll(() async {
    await AppDatabase.instance.close();
    await booksA.close();
    await booksB.close();
    await tempDir.delete(recursive: true);
  });

  Future<
    ({LedgerBook aBook, SharedBookService serviceA, int entityId, int txId})
  >
  seedSharedBook(Map<String, String> secretsA) async {
    final aBook = await booksA.activeBook();
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Rahul',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final txId = await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 50000,
      paymentMode: PaymentMode.upi,
      date: now,
      time: '10:00',
      description: 'Groceries',
    );
    final serviceA = makeService(secretsA, booksA);
    await serviceA.shareCurrentBook(password: 'bookpass1');
    return (aBook: aBook, serviceA: serviceA, entityId: entityId, txId: txId);
  }

  test('share then join mirrors data with identical sync IDs; edits, trash and '
      'purge propagate (last-write-wins)', () async {
    final secretsA = <String, String>{};
    final seeded = await seedSharedBook(secretsA);
    final stateA = await seeded.serviceA.state();
    expect(stateA.enabled, isTrue);
    final wallet = stateA.walletId!;
    expect(SyncIds.isValidWalletId(stateA.formattedWalletId), isTrue);
    expect((await booksA.byWalletId(wallet))?.id, seeded.aBook.id);

    // Nothing readable at rest on the "server".
    final allEnc = backend.store.values.expand((r) => r.enc.values).join(' ');
    expect(allEnc.contains('Groceries'), isFalse);
    expect(allEnc.contains('Rahul'), isFalse);

    final aTx = await transactions.getById(seeded.txId);
    final aSyncId = aTx!.syncId;

    // --- Phone B joins ---
    final serviceB = makeService(<String, String>{}, booksB);
    final joined = await serviceB.joinBook(
      walletIdInput: stateA.formattedWalletId!,
      password: 'bookpass1',
    );
    expect((await booksB.byWalletId(wallet))?.id, joined.id);

    final bTxs = await transactions.query(const TransactionFilter());
    expect(bTxs, hasLength(1));
    expect(bTxs.single.syncId, aSyncId);
    expect(bTxs.single.amountPaise, 50000);
    expect(bTxs.single.description, 'Groceries');
    expect(bTxs.single.entityName, 'Rahul');

    // --- B edits the amount; A pulls it ---
    final bTx = bTxs.single;
    await transactions.update(
      id: bTx.id,
      entityId: bTx.entityId,
      type: bTx.type,
      amountPaise: 75000,
      paymentModeKey: bTx.paymentModeKey,
      date: bTx.date,
      time: bTx.time,
      description: bTx.description,
      isRecoverable: bTx.isRecoverable,
      isRepayable: bTx.isRepayable,
    );
    await serviceB.syncNow();
    await booksA.switchTo(seeded.aBook);
    await seeded.serviceA.syncNow();
    final aAfterEdit = await transactions.getById(seeded.txId);
    expect(aAfterEdit!.amountPaise, 75000);

    // --- B trashes it; A sees it in trash (restorable) ---
    await booksB.switchTo(joined);
    await transactions.delete(bTx.id);
    await serviceB.syncNow();
    await booksA.switchTo(seeded.aBook);
    await seeded.serviceA.syncNow();
    expect(await transactions.getById(seeded.txId), isNull);
    final aDeleted = await transactions.listDeleted();
    expect(aDeleted.map((t) => t.syncId), contains(aSyncId));

    // --- A purges it; B's copy is hard-deleted via tombstone ---
    await transactions.purge(seeded.txId);
    await seeded.serviceA.syncNow();
    await booksB.switchTo(joined);
    await serviceB.syncNow();
    expect(await transactions.getById(bTx.id), isNull);
    expect(await transactions.listDeleted(), isEmpty);
  });

  test('join rejects a wrong password and a malformed Wallet ID', () async {
    final seeded = await seedSharedBook(<String, String>{});
    final wallet = (await seeded.serviceA.state()).formattedWalletId!;
    final serviceB = makeService(<String, String>{}, booksB);

    await expectLater(
      serviceB.joinBook(walletIdInput: wallet, password: 'wrong-pass'),
      throwsA(isA<SyncCryptoException>()),
    );
    await expectLater(
      serviceB.joinBook(walletIdInput: 'not-a-wallet', password: 'bookpass1'),
      throwsArgumentError,
    );
    await expectLater(
      serviceB.joinBook(
        walletIdInput: 'ABCD-EFGH-JKMN', // valid shape, unknown book
        password: 'bookpass1',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('a stale local edit does not overwrite a newer remote edit', () async {
    final seeded = await seedSharedBook(<String, String>{});
    final wallet = (await seeded.serviceA.state()).walletId!;
    final serviceB = makeService(<String, String>{}, booksB);
    final joined = await serviceB.joinBook(
      walletIdInput: wallet,
      password: 'bookpass1',
    );
    final bTx = (await transactions.query(const TransactionFilter())).single;

    // B edits and syncs: remote now holds the newest version.
    await transactions.update(
      id: bTx.id,
      entityId: bTx.entityId,
      type: bTx.type,
      amountPaise: 30000,
      paymentModeKey: bTx.paymentModeKey,
      date: bTx.date,
      time: bTx.time,
      description: 'B newest',
      isRecoverable: bTx.isRecoverable,
      isRepayable: bTx.isRepayable,
    );
    await serviceB.syncNow();
    final remoteMs = backend.store[bTx.syncId]!.updatedAtMs;

    // A edits locally but with an older timestamp (clock skew / stale phone),
    // then syncs: the newer remote edit must win, not A's stale one.
    await booksA.switchTo(seeded.aBook);
    final aTx = (await transactions.getById(seeded.txId))!;
    await transactions.update(
      id: aTx.id,
      entityId: aTx.entityId,
      type: aTx.type,
      amountPaise: 20000,
      paymentModeKey: aTx.paymentModeKey,
      date: aTx.date,
      time: aTx.time,
      description: 'A stale',
      isRecoverable: aTx.isRecoverable,
      isRepayable: aTx.isRepayable,
    );
    final db = await AppDatabase.instance.database;
    final staleIso = DateTime.fromMillisecondsSinceEpoch(
      remoteMs - 60000,
      isUtc: true,
    ).toIso8601String();
    await db.update(
      'transactions',
      {'updated_at': staleIso},
      where: 'id = ?',
      whereArgs: [seeded.txId],
    );

    await seeded.serviceA.syncNow();
    final aAfter = await transactions.getById(seeded.txId);
    expect(aAfter!.amountPaise, 30000);
    expect(aAfter.description, 'B newest');

    // And B still has its own newest value (A's stale push was skipped).
    await booksB.switchTo(joined);
    await serviceB.syncNow();
    final bAfter = await transactions.getById(bTx.id);
    expect(bAfter!.amountPaise, 30000);
  });

  test('a virtual book is created once and joined with a single key', () async {
    final serviceA = makeService(<String, String>{}, booksA);
    final created = await serviceA.createVirtualBook(
      name: 'Family ledger',
      secret: 'fixed-strong-secret',
    );

    expect(created.book.isVirtual, isTrue);
    expect((await booksA.byId(created.book.id))!.kind, BookKind.virtual);
    final parsed = BookKeyCodec.decode(created.key);
    expect(parsed.secret, 'fixed-strong-secret');
    expect(
      parsed.formattedWalletId,
      (await serviceA.state()).formattedWalletId,
    );
    expect(await serviceA.currentBookKey(), created.key);

    // The owner enters the first transaction in the new virtual book.
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Ravi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 12000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:15',
      description: 'Lunch',
    );
    await serviceA.syncNow();

    // A second person joins with only the copied key.
    final serviceB = makeService(<String, String>{}, booksB);
    final joined = await serviceB.joinVirtualBook(key: created.key);
    expect(joined.isVirtual, isTrue);
    // The returned book is the fresh registry row, Wallet ID included.
    expect(joined.walletId, parsed.walletId);
    expect((await booksB.byId(joined.id))!.kind, BookKind.virtual);

    final bTxs = await transactions.query(const TransactionFilter());
    expect(bTxs, hasLength(1));
    expect(bTxs.single.description, 'Lunch');
    expect(bTxs.single.entityName, 'Ravi');
    expect(await serviceB.currentBookKey(), created.key);

    // And either person can keep managing it afterwards.
    await transactions.update(
      id: bTxs.single.id,
      entityId: bTxs.single.entityId,
      type: bTxs.single.type,
      amountPaise: 15000,
      paymentModeKey: bTxs.single.paymentModeKey,
      date: bTxs.single.date,
      time: bTxs.single.time,
      description: 'Lunch',
      isRecoverable: bTxs.single.isRecoverable,
      isRepayable: bTxs.single.isRepayable,
    );
    await serviceB.syncNow();
    await booksA.switchTo(created.book);
    await serviceA.syncNow();
    expect(
      (await transactions.query(const TransactionFilter())).single.amountPaise,
      15000,
    );
  });

  test(
    'entity creators sync and multiple virtual books stay separate',
    () async {
      final serviceA = makeService(<String, String>{}, booksA);
      final family = await serviceA.createVirtualBook(
        name: 'Family ledger',
        secret: 'family-strong-secret',
        memberName: 'Asha',
      );
      final raviId = await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Ravi',
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(
        (await entities.rawEntities()).firstWhere(
          (e) => e['name'] == 'Ravi',
        )['created_by'],
        'Asha',
      );
      await transactions.create(
        entityId: raviId,
        type: TransactionType.send,
        amountPaise: 12000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '09:15',
        description: 'Family lunch',
      );
      await serviceA.syncNow();

      // A second virtual book on the same phone, with its own key/data.
      final club = await serviceA.createVirtualBook(
        name: 'Club ledger',
        secret: 'club-strong-secret',
        memberName: 'Asha',
      );
      final nehaId = await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Neha',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await transactions.create(
        entityId: nehaId,
        type: TransactionType.send,
        amountPaise: 5000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '10:00',
        description: 'Club fees',
      );
      await serviceA.syncNow();

      // Phone B joins both books; each shows only its own data and creators.
      final serviceB = makeService(<String, String>{}, booksB);
      await serviceB.joinVirtualBook(key: family.key, memberName: 'Ravi');
      var names = (await entities.rawEntities()).map((e) => e['name']).toList();
      expect(names, contains('Ravi'));
      expect(names, isNot(contains('Neha')));
      expect(
        (await entities.rawEntities()).firstWhere(
          (e) => e['name'] == 'Ravi',
        )['created_by'],
        'Asha',
      );
      var descriptions = (await transactions.query(const TransactionFilter()))
          .map((t) => t.description)
          .toList();
      expect(descriptions, hasLength(1));
      expect(descriptions.single, 'Family lunch');

      await serviceB.joinVirtualBook(key: club.key, memberName: 'Ravi');
      names = (await entities.rawEntities()).map((e) => e['name']).toList();
      expect(names, contains('Neha'));
      expect(names, isNot(contains('Ravi')));
      descriptions = (await transactions.query(const TransactionFilter()))
          .map((t) => t.description)
          .toList();
      expect(descriptions, hasLength(1));
      expect(descriptions.single, 'Club fees');
      expect(
        (await booksB.all()).where((b) => b.isVirtual),
        hasLength(2),
        reason: 'one phone can hold several virtual books at once',
      );

      // Ravi adds an entity in Club; it syncs back to Asha with his name.
      await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Mira',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await serviceB.syncNow();
      await booksA.switchTo(club.book);
      await serviceA.syncNow();
      expect(
        (await entities.rawEntities()).firstWhere(
          (e) => e['name'] == 'Mira',
        )['created_by'],
        'Ravi',
      );
    },
  );

  test('member names travel with transactions between phones', () async {
    final serviceA = makeService(<String, String>{}, booksA);
    final created = await serviceA.createVirtualBook(
      name: 'Family ledger',
      secret: 'fixed-strong-secret',
      memberName: 'Asha',
    );
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Ravi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final lunchId = await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 12000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:15',
      description: 'Lunch',
    );
    // Stamped locally at creation from the book's member name.
    expect((await transactions.getById(lunchId))!.createdBy, 'Asha');
    await serviceA.syncNow();

    // The friend joins with their own name; Asha's entry keeps her name.
    final serviceB = makeService(<String, String>{}, booksB);
    await serviceB.joinVirtualBook(key: created.key, memberName: 'Ravi');
    final bTxs = await transactions.query(const TransactionFilter());
    expect(bTxs.single.description, 'Lunch');
    expect(bTxs.single.createdBy, 'Asha');
    expect(bTxs.single.hasCreator, isTrue);

    // Ravi adds an entry; it is stamped with his name and syncs back to Asha.
    await transactions.create(
      entityId: bTxs.single.entityId,
      type: TransactionType.send,
      amountPaise: 8000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '19:00',
      description: 'Dinner',
    );
    await serviceB.syncNow();
    await booksA.switchTo(created.book);
    await serviceA.syncNow();
    final byDescription = {
      for (final t in await transactions.query(const TransactionFilter()))
        t.description: t.createdBy,
    };
    expect(byDescription['Lunch'], 'Asha');
    expect(byDescription['Dinner'], 'Ravi');
  });

  test(
    'seeded quick spends with legacy NULL identity adopt synced copies',
    () async {
      final serviceA = makeService(<String, String>{}, booksA);
      final created = await serviceA.createVirtualBook(
        name: 'Family ledger',
        secret: 'fixed-strong-secret',
        memberName: 'Asha',
      );
      // Simulate a phone from before deterministic preset IDs: the seeded
      // "Medicine" exists locally with NO sync_id (exactly the row shape
      // behind the reported UNIQUE(label) failure on join).
      final repoA = QuickSpendRepository(AppDatabase.instance);
      await repoA.all();
      final db = await AppDatabase.instance.database;
      await db.update('quick_spends', {
        'sync_id': null,
      }, where: "label = 'Medicine'");
      await serviceA.syncNow();

      // Friend joins: her seeded Medicine (random/preset identity on her
      // phone) must converge with Asha's row instead of colliding.
      final serviceB = makeService(<String, String>{}, booksB);
      await serviceB.joinVirtualBook(key: created.key, memberName: 'Ravi');

      final repoB = QuickSpendRepository(AppDatabase.instance);
      final medicines = (await repoB.all())
          .where((s) => s.label.toLowerCase() == 'medicine')
          .toList();
      expect(medicines, hasLength(1));
      expect(medicines.single.syncId, isNotNull);

      // And the reverse direction also converges without error.
      await booksA.switchTo(created.book);
      await serviceA.syncNow();
      final labelsA = (await repoA.all()).map((s) => s.label).toList();
      expect(labelsA.where((l) => l.toLowerCase() == 'medicine'), hasLength(1));
    },
  );

  test('quick spends sync between phones (create, rename, delete)', () async {
    final serviceA = makeService(<String, String>{}, booksA);
    final created = await serviceA.createVirtualBook(
      name: 'Family ledger',
      secret: 'fixed-strong-secret',
      memberName: 'Asha',
    );
    final repoA = QuickSpendRepository(AppDatabase.instance);
    await repoA.create(
      label: 'Chai',
      description: 'Chai',
      iconName: 'cafe',
      amountPaise: 0,
    );
    await serviceA.syncNow();

    final serviceB = makeService(<String, String>{}, booksB);
    await serviceB.joinVirtualBook(key: created.key, memberName: 'Ravi');
    final repoB = QuickSpendRepository(AppDatabase.instance);
    var labels = (await repoB.all()).map((s) => s.label).toList();
    expect(labels, contains('Chai'));

    // Ravi renames it (amount still optional) and adds a saved amount;
    // Asha receives the renamed item with the new amount.
    final chaiId = (await repoB.all()).firstWhere((s) => s.label == 'Chai').id;
    await repoB.update(
      id: chaiId,
      label: 'Cutting chai',
      description: 'Cutting chai',
      iconName: 'cafe',
      amountPaise: 2000,
    );
    await serviceB.syncNow();
    await booksA.switchTo(created.book);
    await serviceA.syncNow();
    labels = (await repoA.all()).map((s) => s.label).toList();
    expect(labels, contains('Cutting chai'));
    expect(labels, isNot(contains('Chai')));
    expect(
      (await repoA.all())
          .firstWhere((s) => s.label == 'Cutting chai')
          .amountPaise,
      2000,
    );

    // Deleting on one phone removes it on the other after sync.
    await booksB.switchTo(
      (await booksB.all()).firstWhere((b) => b.walletId != null),
    );
    final cuttingId = (await repoB.all())
        .firstWhere((s) => s.label == 'Cutting chai')
        .id;
    await repoB.delete(cuttingId);
    await serviceB.syncNow();
    await booksA.switchTo(created.book);
    await serviceA.syncNow();
    labels = (await repoA.all()).map((s) => s.label).toList();
    expect(labels, isNot(contains('Cutting chai')));
  });

  test('live listener pulls a change without any manual sync', () async {
    final serviceA = makeService(<String, String>{}, booksA);
    final created = await serviceA.createVirtualBook(
      name: 'Family ledger',
      secret: 'fixed-strong-secret',
      memberName: 'Asha',
    );
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Ravi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 12000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:15',
      description: 'First entry',
    );
    await serviceA.syncNow();

    final serviceB = makeService(<String, String>{}, booksB);
    final joined = await serviceB.joinVirtualBook(
      key: created.key,
      memberName: 'Ravi',
    );
    expect(
      (await transactions.query(const TransactionFilter())).single.description,
      'First entry',
    );

    var changes = 0;
    await serviceB.startLiveSync(onChanged: () => changes++);
    Future<void> addOnA(String description, int hour) async {
      await booksA.switchTo(created.book);
      final txId = await transactions.create(
        entityId: entityId,
        type: TransactionType.send,
        amountPaise: 3000,
        paymentMode: PaymentMode.cash,
        date: now,
        time: '$hour:00',
        description: description,
      );
      await serviceA.syncNow();
      final syncId = (await transactions.getById(txId))!.syncId!;
      await booksB.switchTo(joined);
      backend.emitChange([backend.store[syncId]!]);
    }

    Future<bool> waitForOnB(String description) async {
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final descriptions = (await transactions.query(
          const TransactionFilter(),
        )).map((t) => t.description);
        if (descriptions.contains(description)) return true;
      }
      return false;
    }

    try {
      // Asha adds an entry on her phone and syncs; the "server" notifies
      // with just the changed record, which Ravi applies as a delta.
      await addOnA('Live entry', 11);
      expect(await waitForOnB('Live entry'), isTrue);
      expect(changes, greaterThanOrEqualTo(1));

      // A dropped stream resubscribes itself (backoff) and keeps working.
      backend.emitError();
      await Future<void>.delayed(const Duration(seconds: 3));
      await addOnA('Live entry two', 12);
      expect(await waitForOnB('Live entry two'), isTrue);
    } finally {
      serviceB.stopLiveSync();
    }
  });

  test('Firestore collection names match the security rules (plural)', () {
    // firestore.rules only allows shared_books/{id}/entities and
    // /transactions. The sync engine kinds are singular, so the backend must
    // translate — otherwise every real-device push/pull is denied while the
    // in-memory fake (which never sees real paths) still passes.
    expect(FirestoreSyncBackend.collectionNameForKind('entity'), 'entities');
    expect(FirestoreSyncBackend.collectionNameForKind('entities'), 'entities');
    expect(
      FirestoreSyncBackend.collectionNameForKind('transaction'),
      'transactions',
    );
    expect(
      FirestoreSyncBackend.collectionNameForKind('transactions'),
      'transactions',
    );
    expect(
      FirestoreSyncBackend.collectionNameForKind('quick_spend'),
      'quick_spends',
    );
    expect(
      FirestoreSyncBackend.collectionNameForKind('quick_spends'),
      'quick_spends',
    );
  });

  test('sync records survive map serialization round-trip', () {
    final meta = RemoteBookMeta(
      walletId: 'ABCDEFGHJKMN',
      saltBase64: 'c2FsdA==',
      verifier: const {'nonce': 'AA', 'mac': 'BB'},
      displayName: 'Family',
      createdAtMs: 1,
      updatedAtMs: 2,
    );
    final metaBack = RemoteBookMeta.fromMap(meta.toMap());
    expect(metaBack.walletId, meta.walletId);
    expect(metaBack.saltBase64, meta.saltBase64);
    expect(metaBack.verifier, meta.verifier);
    expect(metaBack.displayName, 'Family');

    const record = RemoteRecord(
      syncId: '11111111-2222-4333-8444-555555555555',
      kind: 'transaction',
      updatedAtMs: 42,
      enc: {'nonce': 'AA', 'mac': 'BB', 'cipher': 'CC'},
    );
    final back = RemoteRecord.fromMap(record.syncId, record.toMap());
    expect(back.syncId, record.syncId);
    expect(back.kind, record.kind);
    expect(back.updatedAtMs, 42);
    expect(back.deleted, isFalse);
    expect(back.enc, record.enc);

    final tombstone = RemoteRecord.fromMap(
      'uuid2',
      const RemoteRecord(
        syncId: 'uuid2',
        kind: 'entity',
        updatedAtMs: 7,
        deleted: true,
      ).toMap(),
    );
    expect(tombstone.deleted, isTrue);
    expect(tombstone.enc, isEmpty);
  });

  test('one undecodable record does not block the rest of the pull', () async {
    final serviceA = makeService(<String, String>{}, booksA);
    final created = await serviceA.createVirtualBook(
      name: 'Family ledger',
      secret: 'fixed-strong-secret',
    );
    final entityId = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Ravi',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 12000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:15',
      description: 'Good lunch',
    );
    final badTxId = await transactions.create(
      entityId: entityId,
      type: TransactionType.send,
      amountPaise: 5000,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '10:00',
      description: 'Broken entry',
    );
    await serviceA.syncNow();

    // Damage the server copy of one record, as a truncated upload would.
    final aBad = (await transactions.getById(badTxId))!;
    final badSyncId = aBad.syncId!;
    final damaged = backend.store[badSyncId]!;
    backend.store[badSyncId] = RemoteRecord(
      syncId: damaged.syncId,
      kind: damaged.kind,
      updatedAtMs: damaged.updatedAtMs,
      enc: const {'nonce': 'AA', 'mac': 'AA', 'cipher': 'AA'},
    );

    final serviceB = makeService(<String, String>{}, booksB);
    // The join reports the damaged record, but the good entry still arrives
    // instead of the whole book coming down empty.
    await expectLater(
      serviceB.joinVirtualBook(key: created.key),
      throwsStateError,
    );
    final descriptions = (await transactions.query(const TransactionFilter()))
        .map((t) => t.description ?? '');
    expect(descriptions, contains('Good lunch'));
    expect(descriptions, isNot(contains('Broken entry')));
  });

  test('books never mix: same labels stay separate across syncs', () async {
    final serviceA = makeService(<String, String>{}, booksA);
    final family = await serviceA.createVirtualBook(
      name: 'Family ledger',
      secret: 'family-strong-secret',
      memberName: 'Asha',
    );
    final famEntity = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Shared Name',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: famEntity,
      type: TransactionType.send,
      amountPaise: 11100,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:00',
      description: 'Lunch',
    );
    await serviceA.syncNow();

    final club = await serviceA.createVirtualBook(
      name: 'Club ledger',
      secret: 'club-strong-secret',
      memberName: 'Asha',
    );
    final clubEntity = await entities.create(
      LedgerEntity(
        type: EntityType.person,
        name: 'Shared Name',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await transactions.create(
      entityId: clubEntity,
      type: TransactionType.send,
      amountPaise: 22200,
      paymentMode: PaymentMode.cash,
      date: now,
      time: '09:00',
      description: 'Lunch',
    );
    await serviceA.syncNow();

    // Phone B joins both, then every book is synced again (and a full
    // sync-all round runs, which switches the live database per book).
    final serviceB = makeService(<String, String>{}, booksB);
    await serviceB.joinVirtualBook(key: family.key, memberName: 'Ravi');
    await serviceB.joinVirtualBook(key: club.key, memberName: 'Ravi');
    await serviceB.syncAllVirtualBooksQuietly();
    await serviceA.syncAllVirtualBooksQuietly();

    Future<List<int>> amountsFor(LedgerBook book) async {
      await booksB.switchTo(book);
      final txs = await transactions.query(const TransactionFilter());
      return txs.map((t) => t.amountPaise).toList()..sort();
    }

    // Each local book holds exactly its own entry — never the other's,
    // even though entity names and descriptions are identical.
    expect(await amountsFor(family.book), [11100]);
    expect(await amountsFor(club.book), [22200]);

    // Server-side: each wallet document holds only its own records.
    final famWallet = SyncIds.normalizeWalletId(family.key.split('-')[1]);
    final clubWallet = SyncIds.normalizeWalletId(club.key.split('-')[1]);
    final famTxs = await backend.fetchRecords(famWallet!, 'transaction');
    final clubTxs = await backend.fetchRecords(clubWallet!, 'transaction');
    expect(famTxs, hasLength(1));
    expect(clubTxs, hasLength(1));
    expect(famTxs.single.syncId, isNot(clubTxs.single.syncId));
  });

  test(
    'quiet sync covers every virtual book and restores the open book',
    () async {
      final secretsA = <String, String>{};
      final serviceA = makeService(secretsA, booksA);
      final family = await serviceA.createVirtualBook(
        name: 'Family ledger',
        secret: 'family-strong-secret',
      );
      await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Ravi',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await serviceA.syncNow();

      final defaultBook = await booksA.ensureDefaultBook();
      await booksA.switchTo(defaultBook);
      final club = await serviceA.createVirtualBook(
        name: 'Club ledger',
        secret: 'club-strong-secret',
      );
      await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Neha',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await serviceA.syncNow();

      // Keys are available from any row, even while another book is open.
      expect(await serviceA.keyForBook(family.book), family.key);
      expect(await serviceA.keyForBook(club.book), club.key);

      // A second phone changes only the Family book.
      final serviceB = makeService(<String, String>{}, booksB);
      await serviceB.joinVirtualBook(key: family.key);
      final later = now.add(const Duration(minutes: 1));
      await entities.create(
        LedgerEntity(
          type: EntityType.person,
          name: 'Remote friend',
          createdAt: later,
          updatedAt: later,
        ),
      );
      await serviceB.syncNow();

      await booksA.switchTo(defaultBook);
      final results = await serviceA.syncAllVirtualBooksQuietly();
      expect(results.keys, containsAll(<int>[family.book.id, club.book.id]));
      expect((await booksA.activeBook()).id, defaultBook.id);

      await booksA.switchTo(family.book);
      final familyNames = (await entities.rawEntities())
          .map((row) => row['name'])
          .toSet();
      expect(familyNames, contains('Remote friend'));

      await booksA.switchTo(club.book);
      final clubNames = (await entities.rawEntities())
          .map((row) => row['name'])
          .toSet();
      expect(clubNames, contains('Neha'));
      expect(clubNames, isNot(contains('Remote friend')));
    },
  );
}
