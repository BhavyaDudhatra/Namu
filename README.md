# NAMU

**NAMU** (ನಮು) is a premium, completely offline ledger app for Android and iOS, built with Flutter.
It tracks money you **send to** and **receive from** people and businesses, keeps running
balances you can trust, and exports/backs up everything to local files — no account, no
cloud, no internet required.

- Currency: INR only — `₹1,00,000.00` (Indian digit grouping)
- Dates: `DD-MM-YYYY`
- Storage: on-device SQLite (`namu.db`) with integer paise amounts
- Start state: empty. There is no seeded demo data.

---

## Feature tour

| Area | What it does |
| --- | --- |
| **Home** | Real totals sent/received, total to get / to give, net position, active entity counts, recent transactions, quick actions (Add entity, Send money, Receive money), 6-month send-vs-receive chart, 14-day activity chart, payment-mode breakdown, plus an allocation-aware recovery/overdue summary with total overdue, recoverable outstanding, oldest overdue entity and a **Manage** shortcut. Everything recalculates after any write. |
| **Entities** | People and businesses with contact info, notes, an optional one-time opening balance and an optional soft **credit limit**. Search, type filter, archived toggle, profile page with full ledger, per-entity PDF statement, and an **Outstanding & Overdue** section with original recoverable, total repaid, remaining outstanding, overdue/upcoming amounts, an aging breakdown, transaction-wise remaining amounts, oldest overdue, expected-return warnings and credit-limit status. Deleting an entity that has history archives it instead (history preserved); empty entities can be deleted outright. |
| **Transactions** | Send/receive form with searchable entity picker and inline entity creation, amount, payment mode (Cash, UPI, Bank Transfer, Debit Card, Credit Card, Cheque, Other), date, time, notes, location, due/expected-return date and attachments. Sends can be marked recoverable (expected back) or non-recoverable (gift/expense). Filter by type/mode/date range/amount/location, search, sort, open details, edit, delete. Receive details allow manual or FIFO repayment links; any edit or delete recalculates balances and repairs those links immediately. |
| **Overdue** | Dedicated recovery workspace with total/entity-wise overdue, oldest overdue, allocation-aware transaction-wise outstanding, the four aging buckets, due-status/entity/type/date/amount filters, sorting (oldest, highest amount, entity, due date), expected-return warnings, credit-limit warnings and a repayment shortcut. |
| **Reports** | Presets (today, last 7 days, this month, last month, this year, all time) plus a custom range and person/business filter. Daily, weekly, monthly and yearly breakdowns, send vs receive, payment-mode analytics, per-entity ledgers, receivables and payables, plus an **Aging & overdue** section with bucket cards/chart, entity ranking and oldest overdue transactions. Export the exact filtered view to Excel or PDF. |
| **Reminders** | Payment reminders with entity, due date, amount, notes and pending/completed state. Local notifications at the configured time. Reminders **never** touch balances. |
| **Settings** | Profile name, theme (light/dark/system), notifications on/off and reminder time, PIN lock, biometric unlock, full backup/restore, Excel export/import, clear all data, about/privacy. |

---

## Architecture

Feature-first structure; UI never talks to SQLite directly.

```
lib/
├── main.dart / app.dart          # bootstrap + MaterialApp/theme
├── core/
│   ├── constants/                # app-wide constants (versions, keys, limits)
│   ├── database/                 # AppDatabase: schema, migrations, lifecycle
│   ├── services/                 # FinanceService, backup, exports, notifications, files
│   ├── theme/                    # emerald/gold light + dark themes
│   └── utils/                    # money, dates, validators
├── features/
│   ├── dashboard/                # data: DashboardRepository · presentation
│   ├── entities/                 # data: EntityRepository · list/detail/form
│   ├── transactions/             # SettlementRepository + list/detail/form/filter
│   ├── reports/                  # ReportRepository + OverdueRepository,
│   │                             # report screen + dedicated overdue screen
│   ├── reminders/                # data: ReminderRepository + screens
│   ├── settings/                 # SettingsRepository + screen
│   ├── security/                 # PIN setup, lock screen
│   ├── activity/                 # activity log repository
│   └── shell/                    # gate, lock handling, bottom-nav shell
└── shared/
    ├── models/                   # entities, transactions, filters, report/overdue data
    ├── providers/                # Riverpod wiring (single source of truth)
    └── widgets/                  # cards, async views, money text, dialogs…
```

- **State management:** Riverpod 3 (`Notifier`, `AsyncNotifier`, `Provider`, `FutureProvider`).
  Writes bump a shared `dataRevisionProvider`; dependent providers watch it and re-query,
  so every screen reflects the database without manual refresh calls.
- **Data access:** hand-written repositories over `sqflite` — no code generation, no ORM.
- **Charts:** `fl_chart`. **Excel:** `excel`. **PDF:** `pdf` with bundled Noto Sans TTFs.
- **Files:** `file_picker` (`saveFile` with bytes), `share_plus` for sharing, app-private
  folders for attachments, backups and exports.

---

## Data model

Schema version 5. Foreign keys are enforced (`PRAGMA foreign_keys = ON`).

| Table | Key columns | Notes |
| --- | --- | --- |
| `profiles` | `name` | Single owner profile row, used for greetings/exports. |
| `entities` | `type`, `name`, contact fields, `opening_balance_paise`, `opening_balance_type` (`none`/`get`/`give`), `credit_limit_paise`, `is_archived` | Opening balance is applied exactly once, at creation. `credit_limit_paise` is optional (`NULL` = no limit) and is a warning ceiling, not a block. |
| `transactions` | `entity_id` → entities (**ON DELETE RESTRICT**), `transaction_type` (`send`/`receive`), `amount_paise > 0`, `payment_mode`, `transaction_date`, `transaction_time`, `description`, `location`, `is_recoverable`, `due_date`, `expected_return_date` | `CHECK` constraints guard amounts and enums. Non-recoverable sends are money-out only. |
| `receivable_allocations` | `recoverable_transaction_id` → transactions (**ON DELETE CASCADE**), `receive_transaction_id` → transactions (**ON DELETE CASCADE**), `allocated_amount_paise > 0`, `created_at` | Explicit receive → recoverable-send repayment links. No allocation is created silently. |
| `attachments` | `transaction_id` → transactions (**ON DELETE CASCADE**), `file_path`, `file_type`, `file_name` | Files live in the app documents dir. |
| `reminders` | `entity_id` (**ON DELETE CASCADE**), `amount_paise`, `due_date`, `notes`, `status` (`pending`/`completed`), `notification_id` | Purely informational; no balance effect. |
| `activity_logs` | `action`, `entity_id`, `transaction_id`, `description`, `timestamp` | Human-readable audit trail for dashboard activity. |
| `settings` | `setting_key` (unique), `setting_value` | Theme, notifications, profile name, biometric flag, reminder time, last backup. |

Indexes cover entity type/name/archive/credit-limit, transaction entity/date/type/mode/
due-date/expected-return-date, allocation recoverable/receive ids, attachment
`transaction_id`, and reminder entity/status. Migrations run sequentially in `onUpgrade`;
v4 → v5 is additive (`credit_limit_paise` plus three indexes), so every existing row is
preserved and simply gets `NULL` (= no limit).

### Balance rules

```
signedOpening = +opening          (opening type "get")
              = −opening          (opening type "give")
              =  0                (none)

net balance            = signedOpening + Σ recoverable sent − Σ received
recoverable due        = signedOpening + Σ recoverable sent − Σ linked repayments
non-recoverable out    = Σ non-recoverable sent (gifts/expenses, never receivable)
```

- `net balance > 0` → the entity **owes you** (to get)
- `net balance < 0` → **you owe** the entity (to give)
- `net balance = 0` → settled
- A received amount reduces the net balance immediately, but reduces
  *recoverable due* only when you link it to one or more recoverable sends.
  FIFO and manual linking are both available on the receive detail screen.

All figures are recomputed from rows every time via `FinanceService`. Dashboard
*outstanding* totals include archived entities; entity *counts* exclude them, because
archiving hides an entity without erasing its money.

### Overdue, aging and credit-limit rules

```
effective due date      = due_date, else expected_return_date
days overdue            = calendar days from effective due date to today (>= 0)
transaction outstanding = recoverable SEND amount − explicitly linked repayments (>= 0)
aging bucket            = Not Due | 0–30 | 31–60 | 61+ days overdue
```

- Only **recoverable SEND** transactions with a positive remaining amount are
  receivables. Fully settled sends and gifts/expenses never appear in overdue,
  aging, entity roll-ups or credit-limit usage.
- An unlinked RECEIVE reduces the net balance but does **not** reduce a transaction's
  recoverable due; only a `receivable_allocations` link does.
- `due_date` always wins. `expected_return_date` is used only when `due_date` is absent.
  A passed `expected_return_date` is still surfaced as a review warning even when a
  later `due_date` exists. Calendar-day arithmetic is UTC date-only, so DST cannot
  cause an off-by-one-day bucket error.
- Credit-limit warnings compare the entity's active recoverable outstanding against
  `credit_limit_paise`. They warn only — they never block recording a transaction,
  and they never count gifts/expenses.

Example: Rahul receives `₹1,00,000` from you → Rahul is **to give** `₹1,00,000`.
You receive `₹25,000` from Amit → Amit is **to get** `₹25,000`.

---

## Backup format

Backups are self-contained ZIP files named `namu_<timestamp>.namu.zip`:

```
manifest.json      format/app/schema metadata and row counts
database.json      every table as JSON (profiles, entities, transactions,
                   receivable_allocations, attachments, reminders,
                   activity_logs, settings)
attachments/       receipt files referenced by database.json
README.txt         short human-readable explanation of the archive
```

- Restore validates the manifest and format version, clears the current tables, reinserts
  rows inside a transaction, and remaps attachment paths to the current device. Credit
  limits, due/expected-return dates and repayment allocations are restored with their
  entities and transactions.
- A **safety backup** of existing data is offered/created before a destructive restore.
- PIN hash and salt are deliberately **not** part of the backup — they stay in the
  device's secure storage, so a restored file cannot silently install a lock.
- Unknown/newer format versions are rejected with a clear message rather than
  half-imported.

Excel export produces one workbook with **All Transactions**, **People Ledger**,
**Business Ledger**, **Outstanding Balances** and **Financial Summary** sheets; the
transaction sheet round-trips through the import feature and duplicate rows are skipped.

PDF export produces branded statements (NAMU header, generation date, entity details,
summary, transaction table, totals and outstanding balance) for reports and single
entities, with save/share support.

---

## Security & privacy

- 100% offline. There is no network client, no telemetry, no remote auth.
- Optional PIN (4–6 digits) stored as a salted hash in `flutter_secure_storage`;
  optional biometric unlock via `local_auth`; auto-lock on background/resume.
- Amounts are validated (positive, bounded), enums are constrained in SQLite, and
  destructive actions require confirmation.
- Sensitive values (PIN, hashes) are never logged and never exported.
- Attachment and backup files live in the app-private documents directory.

---

## Building

Flutter 3.47.x / Dart 3.13.x.

```powershell
# Debug
flutter pub get
flutter run

# Tests (unit + real SQLite integration tests)
flutter test

# Release APK
flutter build apk --release
# → build/app/outputs/flutter-apk/app-release.apk
```

### Environment quirks handled in this repo

1. **Android SDK 37.** `flutter_local_notifications` 23 and `androidx.core` 1.19 require
   `compileSdk = 37`. The SDK manager installs that platform as `android-37.0`, while
   AGP looks for `android-37`. Create a junction once:

   ```powershell
   $sdk = "$env:LOCALAPPDATA\Android\Sdk\platforms"
   New-Item -ItemType Junction -Path "$sdk\android-37" -Target "$sdk\android-37.0"
   ```

   `android/app/build.gradle.kts` then pins `compileSdk = 37`.
2. **Kotlin incremental caches on non-system drives.** `android/gradle.properties` sets
   `kotlin.incremental=false` and `kotlin.compiler.execution.strategy=in-process` to avoid
   mmap failures when the project lives on `B:`.
3. `minSdk 24`, Java 17, core-library desugaring (`desugar_jdk_libs 2.1.4`) for
   `java.time` in notifications.

---

## Tests

`flutter test` runs 45 tests:

- **Money/date/utils** — Indian formatting, paise conversion, `DD-MM-YYYY` parsing,
  UTC date-only day differences.
- **Ledger model** — signed opening balance, to-get/to-give/settled states, Rahul/Amit
  examples, report aggregation.
- **Database integration** (`sqflite_common_ffi`, real schema + repositories) — entity
  CRUD/search/archive, opening balance applied once, transaction create/edit/delete
  recalculation, persistence across a full reopen, backup/restore counts, attachment
  remapping, rejection of invalid archives.
- **Settlement** — multiple partial repayments, FIFO, non-recoverable rejection, edit/delete
  repair, over-allocation rejection, net balance vs recoverable due.
- **Overdue/aging/credit limits (17 tests)** — DST-safe `daysPast`, aging boundaries
  (0/30/31/60/61), due-date precedence and expected-return fallback, no-due-date handling,
  editing due dates to change status/aging, soft credit-limit math, exact integer remaining,
  exclusion of settled and non-recoverable sends, unlinked vs linked receipts, oldest overdue,
  passed-return warnings, dashboard/report alignment, filter/sort ranges, v4 → v5 additive
  migration and backup/restore preserving credit limits, dates and allocations.
- **Exports** — complete five-sheet workbook, re-import without duplicates, report and
  entity PDFs generated with bundled fonts.
- **Widget** — currency rendering.

`flutter analyze` reports no issues.

---

## Assumptions & decisions

- **One currency.** INR is fixed; there is no currency picker. Formatting uses the Indian
  numbering system, never Western grouping.
- **Amounts in paise.** All money columns are `INTEGER` paise to avoid floating-point
  drift; conversion happens only at the UI/export boundary.
- **No stored balances.** Balances are derived, so edits/deletes can never desynchronise.
- **Archiving, not deleting, entities with history.** This preserves ledgers and reports
  while hiding the entity from active lists.
- **Opening balance applies once.** It is captured at creation and is not editable
  afterwards; corrections should be made with a normal send/receive transaction.
- **Reminders are informational.** They notify but never move money or balances.
- **Due dates are local calendar dates.** `due_date` is primary; `expected_return_date`
  is only a fallback for aging/overdue. A passed expected return is a warning, not a
  silent rewrite of the due date.
- **Credit limits are advisory.** They apply only to active recoverable sends, never to
  gifts/expenses, and can never prevent a transaction.
- **PIN is device-bound.** It is excluded from backups by design; after restoring on a new
  device you set a PIN again.
- **Clear data** removes rows and app-private attachment files but keeps the schema and
  app settings needed to run.
- **History is kept even after export/import.** Excel import matches on entity name +
  transaction fields to avoid duplicates rather than overwriting.
