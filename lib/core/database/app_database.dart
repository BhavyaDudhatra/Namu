import 'dart:async';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../constants/app_constants.dart';

/// Owns the single SQLite connection for the app.
///
/// Design notes
/// ------------
/// * All amounts are integer paise (`*_paise` columns).
/// * Entity balances are never stored; they are always recalculated from
///   the opening balance + all transactions.
/// * Deleting an entity with history is prevented by `ON DELETE RESTRICT`;
///   the repository archives such entities instead.
/// * Schema migrations are applied in [onUpgrade] sequentially by version.
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  Database? _database;
  String? _path;

  bool get isInitialized => _database != null;

  String get databasePath {
    final value = _path;
    if (value == null) {
      throw StateError('Database has not been initialized yet.');
    }
    return value;
  }

  Future<Database> get database async {
    final value = _database;
    if (value != null) return value;
    return _open();
  }

  Future<void> initialize() async {
    await database;
  }

  /// Switches the live connection to another book's database file.
  /// Existing books keep their own files untouched.
  Future<void> switchToBookFile(String fileName) async {
    final databasesPath = await getDatabasesPath();
    final path = p.join(databasesPath, fileName);
    if (_path == path && _database != null) return;
    await close();
    _path = path;
    await database;
  }

  Future<Database> _open() async {
    final existing = _database;
    if (existing != null) return existing;

    final databasesPath = await getDatabasesPath();
    _path ??= p.join(databasesPath, AppConstants.databaseName);

    _database = await openDatabase(
      _path!,
      version: AppConstants.databaseVersion,
      onConfigure: _onConfigure,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onDowngrade: onDatabaseDowngradeDelete,
    );
    return _database!;
  }

  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE profiles (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE entities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL CHECK (type IN ('person', 'business')),
        name TEXT NOT NULL,
        phone TEXT,
        email TEXT,
        address TEXT,
        notes TEXT,
        opening_balance_paise INTEGER NOT NULL DEFAULT 0
          CHECK (opening_balance_paise >= 0),
        opening_balance_type TEXT NOT NULL DEFAULT 'none'
          CHECK (opening_balance_type IN ('none', 'get', 'give')),
        -- Optional recovery ceiling. NULL means no configured limit.
        credit_limit_paise INTEGER
          CHECK (credit_limit_paise IS NULL OR credit_limit_paise >= 0),
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL COLLATE NOCASE UNIQUE,
        color_value INTEGER,
        is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL COLLATE NOCASE UNIQUE,
        color_value INTEGER,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE payment_modes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL COLLATE NOCASE UNIQUE,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_id INTEGER NOT NULL,
        transaction_type TEXT NOT NULL
          CHECK (transaction_type IN ('send', 'receive')),
        amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
        payment_mode TEXT NOT NULL,
        transaction_date TEXT NOT NULL,
        transaction_time TEXT NOT NULL,
        description TEXT,
        location TEXT,
        -- For sent money: 1 = expected back (affects balance), 0 = gift/expense (no balance).
        is_recoverable INTEGER NOT NULL DEFAULT 1 CHECK (is_recoverable IN (0, 1)),
        -- For received money: 1 = borrowed money that must be repaid, 0 = ordinary income.
        is_repayable INTEGER NOT NULL DEFAULT 0 CHECK (is_repayable IN (0, 1)),
        due_date TEXT,
        expected_return_date TEXT,
        -- Optional organization. Deleting a category clears this reference.
        category_id INTEGER,
        -- Trash: NULL = live. Non-null timestamps move the row to trash
        -- without deleting its allocations or attachment files.
        deleted_at TEXT,
        -- Multi-currency: amount_paise is always canonical INR paise.
        -- Foreign entries also keep the original amount + rate snapshot.
        currency_code TEXT NOT NULL DEFAULT 'INR',
        original_amount_minor INTEGER,
        currency_rate_micro INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (entity_id) REFERENCES entities (id)
          ON UPDATE CASCADE ON DELETE RESTRICT,
        FOREIGN KEY (category_id) REFERENCES categories (id)
          ON UPDATE CASCADE ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE transaction_tags (
        transaction_id INTEGER NOT NULL,
        tag_id INTEGER NOT NULL,
        PRIMARY KEY (transaction_id, tag_id),
        FOREIGN KEY (transaction_id) REFERENCES transactions (id)
          ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (tag_id) REFERENCES tags (id)
          ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE attachments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        transaction_id INTEGER NOT NULL,
        file_path TEXT NOT NULL,
        file_type TEXT NOT NULL,
        file_name TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (transaction_id) REFERENCES transactions (id)
          ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_id INTEGER NOT NULL,
        amount_paise INTEGER NOT NULL DEFAULT 0 CHECK (amount_paise >= 0),
        due_date TEXT NOT NULL,
        notes TEXT,
        status TEXT NOT NULL DEFAULT 'pending'
          CHECK (status IN ('pending', 'completed')),
        notification_id INTEGER,
        created_at TEXT NOT NULL,
        FOREIGN KEY (entity_id) REFERENCES entities (id)
          ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE activity_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        action TEXT NOT NULL,
        entity_id INTEGER,
        transaction_id INTEGER,
        description TEXT,
        timestamp TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE settings (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        setting_key TEXT NOT NULL UNIQUE,
        setting_value TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE receivable_allocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        recoverable_transaction_id INTEGER NOT NULL,
        receive_transaction_id INTEGER NOT NULL,
        allocated_amount_paise INTEGER NOT NULL CHECK (allocated_amount_paise > 0),
        created_at TEXT NOT NULL,
        FOREIGN KEY (recoverable_transaction_id) REFERENCES transactions (id)
          ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (receive_transaction_id) REFERENCES transactions (id)
          ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE payable_allocations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payable_transaction_id INTEGER NOT NULL,
        repayment_transaction_id INTEGER NOT NULL,
        allocated_amount_paise INTEGER NOT NULL CHECK (allocated_amount_paise > 0),
        created_at TEXT NOT NULL,
        FOREIGN KEY (payable_transaction_id) REFERENCES transactions (id)
          ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (repayment_transaction_id) REFERENCES transactions (id)
          ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE recurring_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_id INTEGER NOT NULL,
        transaction_type TEXT NOT NULL CHECK (transaction_type IN ('send','receive')),
        amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
        payment_mode TEXT NOT NULL,
        frequency TEXT NOT NULL,
        interval_count INTEGER NOT NULL DEFAULT 1 CHECK (interval_count > 0),
        start_date TEXT NOT NULL,
        end_date TEXT,
        next_due_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','paused')),
        auto_create INTEGER NOT NULL DEFAULT 0 CHECK (auto_create IN (0,1)),
        description TEXT,
        location TEXT,
        is_recoverable INTEGER NOT NULL DEFAULT 1 CHECK (is_recoverable IN (0,1)),
        is_repayable INTEGER NOT NULL DEFAULT 0 CHECK (is_repayable IN (0,1)),
        category_id INTEGER,
        last_generated_date TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (entity_id) REFERENCES entities (id) ON UPDATE CASCADE ON DELETE RESTRICT,
        FOREIGN KEY (category_id) REFERENCES categories (id) ON UPDATE CASCADE ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE recurring_rule_tags (
        rule_id INTEGER NOT NULL,
        tag_id INTEGER NOT NULL,
        PRIMARY KEY (rule_id, tag_id),
        FOREIGN KEY (rule_id) REFERENCES recurring_rules (id) ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (tag_id) REFERENCES tags (id) ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE recurring_occurrences (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        rule_id INTEGER NOT NULL,
        scheduled_date TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('pending','generated','skipped')),
        generated_transaction_id INTEGER,
        created_at TEXT NOT NULL,
        processed_at TEXT,
        FOREIGN KEY (rule_id) REFERENCES recurring_rules (id) ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (generated_transaction_id) REFERENCES transactions (id) ON UPDATE CASCADE ON DELETE SET NULL,
        UNIQUE(rule_id, scheduled_date)
      )
    ''');

    await db.execute('''
      CREATE TABLE transaction_templates (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL COLLATE NOCASE UNIQUE,
        entity_id INTEGER NOT NULL,
        transaction_type TEXT NOT NULL CHECK (transaction_type IN ('send','receive')),
        amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
        payment_mode TEXT NOT NULL,
        transaction_time TEXT NOT NULL DEFAULT '09:00',
        description TEXT,
        location TEXT,
        is_recoverable INTEGER NOT NULL DEFAULT 1 CHECK (is_recoverable IN (0,1)),
        is_repayable INTEGER NOT NULL DEFAULT 0 CHECK (is_repayable IN (0,1)),
        due_date TEXT,
        expected_return_date TEXT,
        category_id INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (entity_id) REFERENCES entities (id) ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (category_id) REFERENCES categories (id) ON UPDATE CASCADE ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE template_tags (
        template_id INTEGER NOT NULL,
        tag_id INTEGER NOT NULL,
        PRIMARY KEY (template_id, tag_id),
        FOREIGN KEY (template_id) REFERENCES transaction_templates (id) ON UPDATE CASCADE ON DELETE CASCADE,
        FOREIGN KEY (tag_id) REFERENCES tags (id) ON UPDATE CASCADE ON DELETE CASCADE
      )
    ''');

    await db.execute('CREATE INDEX idx_entities_type ON entities (type)');
    await db.execute('CREATE INDEX idx_entities_name ON entities (name)');
    await db.execute(
      'CREATE INDEX idx_entities_archived ON entities (is_archived)',
    );
    await db.execute(
      'CREATE INDEX idx_entities_credit_limit ON entities (credit_limit_paise)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_entity ON transactions (entity_id)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_date ON transactions (transaction_date)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_type ON transactions (transaction_type)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_mode ON transactions (payment_mode)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_due_date ON transactions (due_date)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_expected_return_date ON transactions (expected_return_date)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_repayable ON transactions (is_repayable)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_deleted ON transactions (deleted_at)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_currency ON transactions (currency_code)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_category ON transactions (category_id)',
    );
    await db.execute(
      'CREATE INDEX idx_transaction_tags_tag ON transaction_tags (tag_id)',
    );
    await db.execute(
      'CREATE INDEX idx_payment_modes_name ON payment_modes (name)',
    );
    await db.execute(
      'CREATE INDEX idx_attachments_transaction ON attachments (transaction_id)',
    );
    await db.execute(
      'CREATE INDEX idx_reminders_entity ON reminders (entity_id)',
    );
    await db.execute('CREATE INDEX idx_reminders_status ON reminders (status)');
    await db.execute(
      'CREATE INDEX idx_alloc_recoverable ON receivable_allocations (recoverable_transaction_id)',
    );
    await db.execute(
      'CREATE INDEX idx_alloc_receive ON receivable_allocations (receive_transaction_id)',
    );
    await db.execute(
      'CREATE INDEX idx_payable_alloc_payable ON payable_allocations (payable_transaction_id)',
    );
    await db.execute(
      'CREATE INDEX idx_payable_alloc_repayment ON payable_allocations (repayment_transaction_id)',
    );
    await db.execute(
      'CREATE INDEX idx_recurring_rules_next ON recurring_rules (status, next_due_date)',
    );
    await db.execute(
      'CREATE INDEX idx_recurring_rules_entity ON recurring_rules (entity_id)',
    );
    await db.execute(
      'CREATE INDEX idx_recurring_occurrences_rule ON recurring_occurrences (rule_id, scheduled_date)',
    );
    await db.execute(
      'CREATE INDEX idx_transaction_templates_name ON transaction_templates (name)',
    );
    await db.execute(
      'CREATE INDEX idx_transaction_templates_entity ON transaction_templates (entity_id)',
    );
    await db.execute(
      'CREATE INDEX idx_template_tags_tag ON template_tags (tag_id)',
    );

    await _seedDefaults(db);
  }

  Future<void> _seedDefaults(DatabaseExecutor db) async {
    const defaults = <String, String>{
      AppConstants.settingThemeMode: 'system',
      AppConstants.settingNotifications: '1',
      AppConstants.settingProfileName: '',
      AppConstants.settingBiometric: '0',
      AppConstants.settingLastBackupAt: '',
      AppConstants.settingReminderTime: AppConstants.defaultReminderTime,
      AppConstants.settingOnboardingDone: '0',
    };
    for (final entry in defaults.entries) {
      await db.insert('settings', {
        'setting_key': entry.key,
        'setting_value': entry.value,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await db.insert('profiles', {
      'name': '',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Sequential schema migrations. Every future version gets one case.
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    var version = oldVersion;
    while (version < newVersion) {
      switch (version) {
        case 1:
          await db.execute(
            "ALTER TABLE transactions ADD COLUMN is_recoverable INTEGER NOT NULL DEFAULT 1 CHECK (is_recoverable IN (0, 1))",
          );
          break;
        case 2:
          await db.execute("ALTER TABLE transactions ADD COLUMN due_date TEXT");
          await db.execute(
            "ALTER TABLE transactions ADD COLUMN expected_return_date TEXT",
          );
          break;
        case 3:
          await db.execute('''
            CREATE TABLE IF NOT EXISTS receivable_allocations (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              recoverable_transaction_id INTEGER NOT NULL,
              receive_transaction_id INTEGER NOT NULL,
              allocated_amount_paise INTEGER NOT NULL CHECK (allocated_amount_paise > 0),
              created_at TEXT NOT NULL,
              FOREIGN KEY (recoverable_transaction_id) REFERENCES transactions (id)
                ON UPDATE CASCADE ON DELETE CASCADE,
              FOREIGN KEY (receive_transaction_id) REFERENCES transactions (id)
                ON UPDATE CASCADE ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_alloc_recoverable ON receivable_allocations (recoverable_transaction_id)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_alloc_receive ON receivable_allocations (receive_transaction_id)',
          );
          break;
        case 4:
          // Optional credit ceiling only. Existing rows keep every value and
          // receive NULL, which the app treats as "no limit".
          await db.execute(
            'ALTER TABLE entities ADD COLUMN credit_limit_paise INTEGER '
            'CHECK (credit_limit_paise IS NULL OR credit_limit_paise >= 0)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_entities_credit_limit '
            'ON entities (credit_limit_paise)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_transactions_due_date '
            'ON transactions (due_date)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_transactions_expected_return_date '
            'ON transactions (expected_return_date)',
          );
          break;
        case 5:
          // Organization is additive: uncategorized/untagged rows stay valid.
          await db.execute('''
            CREATE TABLE IF NOT EXISTS categories (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL COLLATE NOCASE UNIQUE,
              color_value INTEGER,
              is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS tags (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL COLLATE NOCASE UNIQUE,
              color_value INTEGER,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute(
            'ALTER TABLE transactions ADD COLUMN category_id INTEGER '
            'REFERENCES categories (id) ON UPDATE CASCADE ON DELETE SET NULL',
          );
          await db.execute('''
            CREATE TABLE IF NOT EXISTS transaction_tags (
              transaction_id INTEGER NOT NULL,
              tag_id INTEGER NOT NULL,
              PRIMARY KEY (transaction_id, tag_id),
              FOREIGN KEY (transaction_id) REFERENCES transactions (id)
                ON UPDATE CASCADE ON DELETE CASCADE,
              FOREIGN KEY (tag_id) REFERENCES tags (id)
                ON UPDATE CASCADE ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_transactions_category '
            'ON transactions (category_id)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_transaction_tags_tag '
            'ON transaction_tags (tag_id)',
          );
          break;
        case 6:
          // Custom payment modes. Existing transaction.payment_mode values remain valid.
          await db.execute('''
            CREATE TABLE IF NOT EXISTS payment_modes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL COLLATE NOCASE UNIQUE,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_payment_modes_name ON payment_modes (name)',
          );
          break;
        case 7:
          await db.execute('''
            CREATE TABLE IF NOT EXISTS recurring_rules (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              entity_id INTEGER NOT NULL,
              transaction_type TEXT NOT NULL CHECK (transaction_type IN ('send','receive')),
              amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
              payment_mode TEXT NOT NULL,
              frequency TEXT NOT NULL,
              interval_count INTEGER NOT NULL DEFAULT 1 CHECK (interval_count > 0),
              start_date TEXT NOT NULL,
              end_date TEXT,
              next_due_date TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active','paused')),
              auto_create INTEGER NOT NULL DEFAULT 0 CHECK (auto_create IN (0,1)),
              description TEXT,
              location TEXT,
              is_recoverable INTEGER NOT NULL DEFAULT 1 CHECK (is_recoverable IN (0,1)),
              category_id INTEGER,
              last_generated_date TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              FOREIGN KEY (entity_id) REFERENCES entities (id) ON UPDATE CASCADE ON DELETE RESTRICT,
              FOREIGN KEY (category_id) REFERENCES categories (id) ON UPDATE CASCADE ON DELETE SET NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS recurring_rule_tags (
              rule_id INTEGER NOT NULL,
              tag_id INTEGER NOT NULL,
              PRIMARY KEY (rule_id, tag_id),
              FOREIGN KEY (rule_id) REFERENCES recurring_rules (id) ON UPDATE CASCADE ON DELETE CASCADE,
              FOREIGN KEY (tag_id) REFERENCES tags (id) ON UPDATE CASCADE ON DELETE CASCADE
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS recurring_occurrences (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              rule_id INTEGER NOT NULL,
              scheduled_date TEXT NOT NULL,
              status TEXT NOT NULL CHECK (status IN ('pending','generated','skipped')),
              generated_transaction_id INTEGER,
              created_at TEXT NOT NULL,
              processed_at TEXT,
              FOREIGN KEY (rule_id) REFERENCES recurring_rules (id) ON UPDATE CASCADE ON DELETE CASCADE,
              FOREIGN KEY (generated_transaction_id) REFERENCES transactions (id) ON UPDATE CASCADE ON DELETE SET NULL,
              UNIQUE(rule_id, scheduled_date)
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_recurring_rules_next ON recurring_rules (status, next_due_date)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_recurring_rules_entity ON recurring_rules (entity_id)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_recurring_occurrences_rule ON recurring_occurrences (rule_id, scheduled_date)',
          );
          break;
        case 8:
          // Transaction templates are additive. No existing transaction,
          // balance or recurring row is changed by this migration.
          await db.execute('''
            CREATE TABLE IF NOT EXISTS transaction_templates (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL COLLATE NOCASE UNIQUE,
              entity_id INTEGER NOT NULL,
              transaction_type TEXT NOT NULL CHECK (transaction_type IN ('send','receive')),
              amount_paise INTEGER NOT NULL CHECK (amount_paise > 0),
              payment_mode TEXT NOT NULL,
              transaction_time TEXT NOT NULL DEFAULT '09:00',
              description TEXT,
              location TEXT,
              is_recoverable INTEGER NOT NULL DEFAULT 1 CHECK (is_recoverable IN (0,1)),
              due_date TEXT,
              expected_return_date TEXT,
              category_id INTEGER,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              FOREIGN KEY (entity_id) REFERENCES entities (id) ON UPDATE CASCADE ON DELETE CASCADE,
              FOREIGN KEY (category_id) REFERENCES categories (id) ON UPDATE CASCADE ON DELETE SET NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS template_tags (
              template_id INTEGER NOT NULL,
              tag_id INTEGER NOT NULL,
              PRIMARY KEY (template_id, tag_id),
              FOREIGN KEY (template_id) REFERENCES transaction_templates (id) ON UPDATE CASCADE ON DELETE CASCADE,
              FOREIGN KEY (tag_id) REFERENCES tags (id) ON UPDATE CASCADE ON DELETE CASCADE
            )
          ''');
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_transaction_templates_name '
            'ON transaction_templates (name)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_transaction_templates_entity '
            'ON transaction_templates (entity_id)',
          );
          await db.execute(
            'CREATE INDEX IF NOT EXISTS idx_template_tags_tag ON template_tags (tag_id)',
          );
          break;
        case 9:
          // Financial obligations are additive: existing receives become
          // non-repayable (the default) and are never inferred to be loans.
          // Existing sends keep their stored recoverable flag untouched.
          // Guards keep partial/legacy test schemas and interrupted upgrades
          // from failing on a repeated or absent optional table.
          if (await _tableExists(db, 'transactions') &&
              !await _columnExists(db, 'transactions', 'is_repayable')) {
            await db.execute(
              "ALTER TABLE transactions ADD COLUMN is_repayable INTEGER NOT NULL DEFAULT 0 CHECK (is_repayable IN (0, 1))",
            );
          }
          if (await _tableExists(db, 'transaction_templates') &&
              !await _columnExists(
                db,
                'transaction_templates',
                'is_repayable',
              )) {
            await db.execute(
              "ALTER TABLE transaction_templates ADD COLUMN is_repayable INTEGER NOT NULL DEFAULT 0 CHECK (is_repayable IN (0,1))",
            );
          }
          if (await _tableExists(db, 'recurring_rules') &&
              !await _columnExists(db, 'recurring_rules', 'is_repayable')) {
            await db.execute(
              "ALTER TABLE recurring_rules ADD COLUMN is_repayable INTEGER NOT NULL DEFAULT 0 CHECK (is_repayable IN (0,1))",
            );
          }
          if (await _tableExists(db, 'transactions')) {
            await db.execute('''
              CREATE TABLE IF NOT EXISTS payable_allocations (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                payable_transaction_id INTEGER NOT NULL,
                repayment_transaction_id INTEGER NOT NULL,
                allocated_amount_paise INTEGER NOT NULL CHECK (allocated_amount_paise > 0),
                created_at TEXT NOT NULL,
                FOREIGN KEY (payable_transaction_id) REFERENCES transactions (id)
                  ON UPDATE CASCADE ON DELETE CASCADE,
                FOREIGN KEY (repayment_transaction_id) REFERENCES transactions (id)
                  ON UPDATE CASCADE ON DELETE CASCADE
              )
            ''');
            if (await _columnExists(db, 'transactions', 'is_repayable')) {
              await db.execute(
                'CREATE INDEX IF NOT EXISTS idx_transactions_repayable '
                'ON transactions (is_repayable)',
              );
            }
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_payable_alloc_payable '
              'ON payable_allocations (payable_transaction_id)',
            );
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_payable_alloc_repayment '
              'ON payable_allocations (repayment_transaction_id)',
            );
          }
          break;
        case 10:
          // Trash is additive: every existing row stays live (deleted_at NULL).
          if (await _tableExists(db, 'transactions') &&
              !await _columnExists(db, 'transactions', 'deleted_at')) {
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN deleted_at TEXT',
            );
          }
          if (await _tableExists(db, 'transactions')) {
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_transactions_deleted '
              'ON transactions (deleted_at)',
            );
          }
          break;
        case 11:
          // Multi-currency is additive: existing rows are INR with a null
          // original amount/rate, so every balance is unchanged.
          if (await _tableExists(db, 'transactions') &&
              !await _columnExists(db, 'transactions', 'currency_code')) {
            await db.execute(
              "ALTER TABLE transactions ADD COLUMN currency_code TEXT NOT NULL DEFAULT 'INR'",
            );
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN original_amount_minor INTEGER',
            );
            await db.execute(
              'ALTER TABLE transactions ADD COLUMN currency_rate_micro INTEGER',
            );
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_transactions_currency '
              'ON transactions (currency_code)',
            );
          }
          break;
        default:
          break;
      }
      version++;
    }
  }

  static Future<bool> _tableExists(DatabaseExecutor db, String table) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    return rows.isNotEmpty;
  }

  static Future<bool> _columnExists(
    DatabaseExecutor db,
    String table,
    String column,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return rows.any((row) => row['name'] == column);
  }

  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) async {
    final db = await database;
    return db.transaction<T>(action);
  }

  /// Clears every user record while keeping the schema intact.
  ///
  /// Used by "Clear application data" and by backup restore. Attachment files
  /// are removed by the caller because they live on the file system.
  Future<void> clearAllData() async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.delete('template_tags');
      await txn.delete('transaction_templates');
      await txn.delete('recurring_occurrences');
      await txn.delete('recurring_rule_tags');
      await txn.delete('recurring_rules');
      await txn.delete('payable_allocations');
      await txn.delete('receivable_allocations');
      await txn.delete('transaction_tags');
      await txn.delete('attachments');
      await txn.delete('reminders');
      await txn.delete('transactions');
      await txn.delete('tags');
      await txn.delete('categories');
      await txn.delete('payment_modes');
      await txn.delete('entities');
      await txn.delete('activity_logs');
      await txn.delete('settings');
      await txn.delete('profiles');
      await _seedDefaults(txn);
    });
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  /// Used by destructive "clear everything" flows. Not used for routine
  /// entity deletion, which must preserve financial history.
  Future<void> deleteDatabaseFile() async {
    await close();
    final databasesPath = await getDatabasesPath();
    final path = _path ?? p.join(databasesPath, AppConstants.databaseName);
    await deleteDatabase(path);
    _path = path;
    await database;
  }

  Future<void> vacuum() async {
    final db = await database;
    await db.execute('VACUUM');
  }
}
