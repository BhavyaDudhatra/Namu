# NAMU development progress

## Current state

- Branch: `development` (created from `main` without discarding existing uncommitted work)
- Database schema: **v19**
- Analyzer: clean
- Test suite: **207/207 passing**
- App remains offline-first; live virtual-book sync (single NAMU key, with legacy
  Wallet ID + password support, via Firebase Firestore) is opt-in per virtual book.
  All money is integer paise; dates are local calendar dates.
- Release split APKs rebuilt after Batch 54 (source `8eda460`), all using the existing
  debug signing key: `app-arm64-v8a-release.apk` (27,989,161 bytes, SHA-256
  `CBB930B1FA67F1828C3855E739A637E21D78862696A08D89D767E72AAD2CF333`),
  `app-armeabi-v7a-release.apk` (26,211,333 bytes, SHA-256
  `8D459374A590CA399344C83A2A69630D19F1C5599C5A457EE6DE2FE33D4C35BF`), and
  `app-x86_64-release.apk` (29,611,693 bytes, SHA-256
  `C3E9C8A921AD387595283BE432631518B6A89EB25C072D6CEDBFA37CF91503C8`).
- Firebase project **`namu-2026`** (user-owned, `dudhatrabhavya880@gmail.com`, project number
  `683841245770`) is now the live-sync backend. **Anonymous sign-in is enabled and verified**
  via the Identity Toolkit Admin config API (`signIn.anonymous.enabled = true`). Real
  two-phone verification is still `MANUAL_DEVICE_VERIFICATION_PENDING`: create a virtual
  book, share its one NAMU key, join on another phone, edit on both, and confirm the
  start/resume multi-book sync (see Batch 33C).

## Batches

### Batch 55 - Rebuilt release APKs after Batch 54

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `8eda460`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,989,161 bytes,
  SHA-256 `CBB930B1FA67F1828C3855E739A637E21D78862696A08D89D767E72AAD2CF333`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,211,333 bytes,
  SHA-256 `8D459374A590CA399344C83A2A69630D19F1C5599C5A457EE6DE2FE33D4C35BF`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,611,693 bytes,
  SHA-256 `C3E9C8A921AD387595283BE432631518B6A89EB25C072D6CEDBFA37CF91503C8`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `148da5ef5d85610b82de08c58b6bc02cca468503` (`docs: record rebuilt release APKs (55)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 54 - Book isolation audit + sync guard (books never mix)

**Audit findings (all verified in code)**

- Each book is a separate SQLite file (`namu.db` for the default book,
  `namu_book_<ts>.db` otherwise) behind one live connection switched only
  via `BooksRepository.switchTo`; every repository resolves the database
  through that connection, so no query can read another book's tables.
- Sync addressing is per wallet throughout: documents live under
  `shared_books/{walletId}/…` with per-wallet encryption secrets in secure
  storage, per-book sync settings inside each book database, tombstones in
  the owning book's file, and join refuses a wallet already present
  (`byWalletId`). Backup/restore and clear-all operate on the open book's
  file only; exports query the open book only.
- The one real leak: `syncAllVirtualBooksQuietly` switched the live
  database between books while a previous book's sync could still be in
  flight, and nothing re-checked the open book mid-sync — a user switching
  books at the wrong moment could apply/push one book's records against
  another book's database/identity.

**Fixes**

- The sync-all round now waits for any in-flight sync before switching to
  the next book.
- `syncNow` stamps the wallet it is syncing (`_syncingWallet`) and
  `_guardBook` re-validates — before fetching, before applying, and before
  pushing — that the same wallet is still the open book and no other book's
  sync is running. Any mismatch aborts loudly with "No data was mixed
  between books" and syncs nothing, instead of ever crossing files.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **207/207 passed** (adds a two-virtual-books isolation
  test with identical entity names/descriptions/labels asserting per-book
  amounts stay separate locally and per-wallet server documents never
  cross).

**Commit / push**

- Commit: `8eda46060128ccf259c8244f07b5a70c4dd9d222` (`fix: guarantee virtual-book data never mixes during sync (54)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 53 - Rebuilt release APKs after Batch 52

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `08123a7`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,625 bytes,
  SHA-256 `072992D3B0737889C807323745E210ECFDBE2EB3554D8C0B7983AE90CC35D575`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,211,333 bytes,
  SHA-256 `593014A6E8F1FAB5F750E676ECD87E12C719B6C6B72310E010E8959F3671EBFF`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,611,693 bytes,
  SHA-256 `90CE813F5B761BF90229E250DE3B8170216A1B50ED396719C5FCE5BBCC0C5216`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `de815909aa6b597a4f3a012bdd65fb8949c464c3` (`docs: record rebuilt release APKs (53)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 52 - Fix quick-spend UNIQUE(label) sync failure on join (device-reported)

**Error (from device)**

- Joining a virtual book failed with "16 shared record(s) could not be
  applied … UNIQUE constraint failed: quick_spends.label" while inserting a
  synced "Medicine" row whose local namesake had no sync_id.

**Root cause**

- Phones install seeded preset quick spends with `sync_id = NULL`. Once
  quick spends sync (Batch 48), each phone pushes its presets under random
  UUIDs, while the other phone already has untitled rows with the same
  labels — applying the remote record inserted a second row per label and
  violated `UNIQUE(label)`. Fixed per user's confirmed decision: the same
  seed label on two phones is the same item and must converge to one.

**Implemented fixes**

- `QuickSpendRepository.seedDefaults` now stamps deterministic preset
  identities (`preset-<label>`), so every install seeds identical sync IDs
  going forward.
- Migration v18 -> v19 repairs existing data: built-in labels collapse onto
  the deterministic preset ID (lowest row kept; NULL-identity duplicates
  removed), and any remaining NULL identities (renamed presets/custom rows
  from before v18) are backfilled (`legacy-<id>`), so stuck rows finally
  sync. No labels or amounts are deleted beyond NULL-identity duplicates of
  the same preset label.
- Defensive apply: `_applyQuickSpendRecord` no longer inserts blindly — with
  no sync-ID match it adopts an existing same-label row (remote wins when
  newer; otherwise the local row keeps its values and adopts the remote
  identity for future last-write-wins), so no future path can reproduce
  this constraint error.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **206/206 passed** (adds a regression test replaying the
  exact device scenario — seeded NULL-identity "Medicine" meeting a synced
  copy — plus the v18 repair migration test).

**Commit / push**

- Commit: `08123a7bb54ed28e6bb7a9b262d5b7f9eaa25c7e` (`fix: quick-spend seed identity collision on virtual-book join (52)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 51 - Rebuilt release APKs after Batch 50

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `6321396`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,625 bytes,
  SHA-256 `141C8743C6752E73255E70A36529A3EAB8A99A6C9111DE38424D7A860D4EC016`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,211,333 bytes,
  SHA-256 `BB57F72E1246459AFF525C85E0F147CDC5FD2E33A4965FCC0D7231B889506671`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,611,693 bytes,
  SHA-256 `0B00CAAB7A23F28EAC83DCC7E99B6F41600E5D0B71021E306742FC1DA8D8537D`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `6092ae1b4e6c8630d35a1b438d51a58d56ad3ab7` (`docs: record rebuilt release APKs (51)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 50 - Hardened live sync: snapshot deltas + automatic resubscribe

**Implemented features**

- **Delta-apply live pull:** `SyncBackend.watchRecords` now delivers the
  records changed in each Firestore snapshot (added/modified mapped through
  `RemoteRecord.fromMap`, removals synthesized as tombstones stamped with
  removal time). `SharedBookService` applies just those records for the open
  book (entities, transactions with its deferred-entity retry, quick spends)
  instead of re-fetching everything on every wake-up, then notifies the UI
  only when something actually applied. Anything the delta path cannot
  handle (entity not arrived yet, a full sync already running, key
  unavailable, damaged record) falls back to the existing debounced full
  sync, so correctness behaviour is unchanged.
- **Self-healing listeners:** a stream error now resubscribes automatically
  with capped exponential backoff (2s → 30s), generation-guarded so stale
  callbacks from a switched book cannot resurrect old listeners; a pending
  restart is cancelled by `stopLiveSync`. AppGate also restarts live sync on
  app resume (in addition to the existing active-book-change restart), so
  listeners dropped while backgrounded recover immediately on return.
- Scope is unchanged and deliberate: live deltas cover the **open** book;
  all books remain covered by start/resume sync, mutation hooks, and the
  one-minute periodic round. Background-when-closed sync (WorkManager/FCM)
  was discussed and deferred — see Batch 48 notes.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **204/204 passed** (extended live test now asserts delta
  application by record and recovery after a simulated stream error with
  resubscribe).

**Commit / push**

- Commit: `63213969733c1ee64f0563439e0bafb0e3694a7f` (`feat: hardened live sync with snapshot deltas and resubscribe (50)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 49 - Rebuilt release APKs after Batch 48

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `3971b1c`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,625 bytes,
  SHA-256 `A2FE771D08BA9C6B801D1277F5825CB55FC0FA7EECA3256A13D644AA71050DAD`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,178,565 bytes,
  SHA-256 `76B9EE6F82A438053864BB8D6EBEF5CDE28E14E8AD89C84A004CCB540A5DE1A5`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,157 bytes,
  SHA-256 `949DE944D6C653F8A320C8A5E4C2ED31CEEEF537E24C1923060B915C9E10CB92`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `adf192c4f8bf4914f1e2b608584641fad8451188` (`docs: record rebuilt release APKs (49)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 48 - Live sync worker, synced quick spends, rename propagation, optional quick-spend amount

**Implemented features**

- **Live sync worker:** `SharedBookService.startLiveSync` subscribes to
  Firestore snapshot streams for the open book's entity/transaction/
  quick-spend collections; any remote change triggers a debounced (800 ms)
  sync and an `onChanged` bump so the UI updates in place — no restart,
  page refresh, or manual Sync now. `AppGate` (re)starts it on launch and
  whenever the active book changes, and stops it on dispose. The Batch 46
  one-minute periodic sync remains as the safety net for non-open books and
  dropped listeners. New `SyncBackend.watchRecords` API (Firestore
  `snapshots()`; fake backend gained a broadcast change controller).
- **Quick spends sync between devices:** quick spends gained a stable
  `sync_id` (schema v18, additive/guarded) and now sync as encrypted
  `quick_spend` records in the plural `quick_spends` Firestore subcollection
  with the same last-write-wins pull/push as entities/transactions —
  creates, renames, amount/icon edits and soft-deletes all propagate.
  `firestore.rules` gained the matching `quick_spends` match and **was
  deployed to `namu-2026`** (`firebase deploy --only firestore:rules`,
  compiled and released successfully). Local quick-spend edits also fire the
  auto-sync hook. Known edge: two phones independently creating the same
  label before syncing can conflict on the label-unique index until one is
  renamed; the affected record is reported like other sync failures.
- **Rename propagation:** renaming a quick spend whose note still equals its
  old name now also moves the note to the new name, and already-recorded
  General transactions carrying the old note are renamed in place
  (description + updated_at, so the change syncs) — the Transactions page
  shows the new title everywhere. Same-word entries for real people and
  unrelated notes are untouched.
- **Optional amount:** the quick-spend editor's Amount field is no longer
  required — blank/0 stores 0 ("Set amount" tile state), on both add and
  edit.

**Database migrations**

- v17 -> v18 is additive: nullable `quick_spends.sync_id` only (guarded).
  Backups carry it automatically.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **204/204 passed** (adds live-listener pull test,
  quick-spend create/rename/delete cross-phone sync test, rename-propagation
  and optional-amount repository tests).

**Commit / push**

- Commit: `3971b1c0c640fd4402db686f04045e029a56e984` (`feat: live sync worker, synced quick spends, rename propagation (48)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 47 - Rebuilt release APKs after Batch 46

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `64afbf5`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,625 bytes,
  SHA-256 `C7DC231B2D90A51D7E448369B8C3B89B30023F4427ADAF24A4F1B3BACA79214A`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,162,181 bytes,
  SHA-256 `248FA1B42A3FF8F627A030F73E29003C80440E2DA7F046D6A84B2142DA0D0BA4`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,157 bytes,
  SHA-256 `DDDC1B9638CA5E96582DC8614CFBD42F5BEB6FAE12C8BA7B176E9F58B02C2127`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `38d16b52516f37c98ae9093afb85ba066ed6f4b2` (`docs: record rebuilt release APKs (47)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 46 - Stronger auto-sync, more transaction filters, note-as-title tiles

**Implemented features**

- **Auto-sync:** virtual books already synced on app start/resume and after
  every local transaction/entity change. They now also auto-sync every
  minute while NAMU is open (periodic round in `AppGate`, cancelled on
  dispose), so a second phone's changes arrive without manual Sync now.
  Periodic rounds only bump the data revision (no settings reload/splash
  flicker); failures stay silent and offline-first behaviour is unchanged.
- **Transaction filters** (`transaction_filter_sheet.dart`): added dropdowns
  for a **specific entity**, a **quick-spend item** (Lunch, Tea / coffee, … —
  exact note match, case-insensitive; stored as new `TransactionFilter`
  fields `entityId` wiring, `description`, `createdBy`), and **Created by**
  (virtual-book member names from `TransactionRepository.distinctCreators`,
  new `transactionCreatorsProvider`). All combine with AND with the existing
  filters; active-filter chips for the new fields appear above the list with
  individual removal, and text search now also matches creator names.
- **Tile titles:** a transaction's note is now the tile title with the entity
  in parentheses — e.g. `Tea / coffee (General)` — instead of showing the
  vague entity name as the title (the note is no longer a separate subtitle
  element). Entries without a note keep the entity name as title; inside an
  entity's own history the note stands alone. Applies everywhere the shared
  `TransactionTile` is used (Transactions, Dashboard recent, Search).

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **200/200 passed** (adds repository tests for entity/item/
  creator filters incl. combined AND and creator listing, plus widget tests
  for the note-as-title tile).

**Commit / push**

- Commit: `64afbf564e791ca0413e56473093927a3b978cd1` (`feat: periodic auto-sync, creator/item/entity filters, note-as-title tiles (46)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 45 - Rebuilt release APKs after Batch 44

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `0036fe8`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,473 bytes,
  SHA-256 `2474F4D0429829B529408A044891663E223DD5A73932C8D284EB34042D7F1DF9`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,162,029 bytes,
  SHA-256 `4E6CA79DEB7C72E96FE1C5B29ACB8BDF8C7D8266AF34D8F2FAC47C5327725197`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,005 bytes,
  SHA-256 `8A1362FB5D17F4DA843FD93BE21BD61F7D1E378E0D5E43041CFD1E1D81A4C440`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `c6fde7493f66849d5c2bec1fd9cd61f584dc0903` (`docs: record rebuilt release APKs (45)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 44 - Create/join more virtual books from any state; entity creator names

**Implemented features**

- The virtual-book card now offers **Create virtual book** and **Join with
  key** in every state (personal book, not-connected virtual book, and as
  extra buttons next to Sync/Show key in a connected virtual book), so one
  phone can hold and switch between several virtual books without first
  opening a personal book. Each book keeps its own key, member name and data.
- Entities now carry their creator too: `entities.created_by` (schema v17,
  additive and guarded) is stamped in `EntityRepository.create` from the same
  per-book member-name setting as transactions, preserved across edits, and
  synced in the encrypted entity payload.
- Display: entity tiles show `by <name>` and the entity detail screen shows
  an "Added by" row, next to the transaction creator from Batch 40. Older
  entities keep a null creator and show no author.

**Database migrations**

- v16 -> v17 is additive: nullable `entities.created_by` only. Backups carry
  it automatically; older backups restore with a null creator.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **194/194 passed** (adds a two-phone test with two virtual
  books on the same devices asserting per-book data isolation, entity
  creator stamping/sync, and transactional creator regression coverage).

**Commit / push**

- Commit: `0036fe80210ea2b59cca25b6fca620a230380b26` (`feat: multiple virtual books entry points + entity creator names (44)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 43 - Rebuilt release APKs after Batch 42

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `b97c298`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded. (Supersedes the Batch 41 APKs, which lacked
  the member-name card row.)

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,473 bytes,
  SHA-256 `68F4A47C602D8E19B41DBE1236CBA46AEE463D2DDA83197B7133A715BB87CB8B`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,162,029 bytes,
  SHA-256 `F522DF59F7D319EA2E86E7E19619DF698251435EC9985B3CB585F471CDE8BEBD`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,005 bytes,
  SHA-256 `CFBC2EE81FBAEC16B8374D59FF1F9587B0DC0AF802CD070AF63232958848EC10`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `1b5edcd408c3964dd4d7c455bb3a8697575cdace` (`docs: record rebuilt release APKs (43)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 42 - Set/change member name from the virtual-book card

- Completes Batch 40 for phones that joined a virtual book before the
  username prompt existed: the shared-book card now shows "Your name in this
  book" (current name or "Not set — tap to add your name") and lets the user
  set/change it, stored in the same per-book setting used for creator
  stamping. No schema change.
- `dart format`, `flutter analyze` (`No issues found!`) and
  `flutter test` (**193/193 passed**) re-run after this UI-only change.

**Commit / push**

- Commit: `b97c298b8ac0c06e8d0d0e0623bd5b7c5dae2eb5` (`feat: set member name from virtual-book card (42)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 41 - Rebuilt release APKs after Batch 40

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `09c1270`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,473 bytes,
  SHA-256 `9FF5D2F133335BDB9C4DFCB200EC0275A48E8081507F4F0826014C1AF35AA685`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,145,645 bytes,
  SHA-256 `55F0A255E7D3CAD10D69513508A3585EE63E37233462529D45978DA7ED8318A8`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,005 bytes,
  SHA-256 `4062F111355F10BFFC726830169FD538ADCFA30FCB697D07AED2421E41EAA18C`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest (member-name prompts, creator display, cross-device sync)
  remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

**Commit / push**

- Commit: `3b5c09a56c5e1c1b7fd22e47ff33a93274fb0ba3` (`docs: record rebuilt release APKs (41)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 40 - Member username for virtual books, shown as transaction creator

**Implemented features**

- Creating a virtual book and joining one with a key now ask for the local
  user's name ("Your name in this book"). Cancelling either prompt aborts
  before anything is created. The name is stored per book database
  (`virtual_member_name` setting) on that phone only.
- Transactions created in a virtual book are stamped with that member name
  (`transactions.created_by`, set in `TransactionRepository.create` from the
  book setting). Editing an entry never changes its original creator;
  personal books have no member name, so their entries stay unstamped.
- The creator travels in the encrypted sync payload, so every phone sharing
  the book sees who added each entry. Older entries (and entries from phones
  that joined before this feature) keep a null creator and simply show no
  author.
- Display: transaction tiles show `by <name>` in the subtitle when present,
  and the transaction detail screen shows a "Created by" row. Stopping
  sharing removes the stored member name with the other sync settings.
- The virtual-book card also shows "Your name in this book" so members who
  joined before the prompt existed can set/change their name there; only
  entries added afterwards carry the new name.

**Database migrations**

- v15 -> v16 is additive: nullable `transactions.created_by` column only,
  guarded (no-op when the column or table is absent, as in partial-schema
  upgrade fixtures). No rows are rewritten; backups include the column
  automatically and older backups restore with a null creator.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **193/193 passed** (adds an end-to-end two-phone test:
  creator stamped on create, preserved on join pull, second member's entry
  stamped with their own name and synced back; v14->v16 upgrade assertion
  updated).

**Commit / push**

- Commit: `09c12704c32af6d77e26504ea13a6420ba77681d` (`feat: virtual-book member names stamped as transaction creator (40)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 39 - Rebuilt release APKs after Batch 38

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `263804b`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,473 bytes,
  SHA-256 `467537394391F1CA472435F2F4268D6BF19650AC574304FD66E6D8E2A07722A9`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,145,645 bytes,
  SHA-256 `B76B784759C7807E613DA8204295DDCDBCF5773F80FEF17EF17687340637FD49`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,005 bytes,
  SHA-256 `B6742DEA823FCE2734334E5F48DCF4D7BA764E967480CF7E3D5CB6D8350D027C`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Real-device retest of cross-device virtual-book sharing remains
  `MANUAL_DEVICE_VERIFICATION_PENDING` until reported from physical phones.

**Commit / push**

- Commit: `d334c37abc848feb3aebd0116ee4165403f0658f` (`docs: record rebuilt release APKs (39)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 38 - Cross-device sync fix (Firestore collection names) + dashboard book name

**Root cause found**

- `firestore.rules` only allows the subcollections `entities` and
  `transactions` under `shared_books/{walletId}`, but the app read/wrote the
  singular collections `entity`/`transaction`. Unmatched subcollections are
  denied by default, so on real devices every record push/pull failed with
  permission-denied while the metadata document (join password check) still
  worked — books joined and looked empty, and nothing ever reached the
  server. The in-memory fake backend filters by each record's `kind` field
  and never sees real Firestore paths, which is why all sync tests passed.

**Implemented fixes**

- `FirestoreSyncBackend` now maps record kinds to the plural Firestore
  collection names the deployed rules allow (`entity` -> `entities`,
  `transaction` -> `transactions`); engine kind strings are unchanged. No
  rules redeploy is needed, and no data was ever written to the singular
  collections (those writes were denied), so existing books simply start
  syncing their full contents on the next sync.
- Dashboard header now shows the currently open book's name (falling back to
  the app name while loading) instead of the static app name, with ellipsis
  for long names. Multiple virtual books remain supported — each book keeps
  its own Wallet ID/secret and syncs independently; books that joined by key
  share the same entities, transactions, categories, tags and groups, while
  attachment files stay on the device they were added on (unchanged).

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **192/192 passed** (adds a regression test locking the
  Firestore collection names to the plural rule paths).

**Commit / push**

- Commit: `263804b1b34dde553d60ad507f03e3e0bff1e0e2` (`fix: plural Firestore collections so virtual books actually sync (38)`)
- GitHub push: confirmed on `origin/development` (same hash).

**Device retest note**

- Install the new APK on every phone that shares a virtual book. On the
  owner phone, open the book and tap Sync now once to upload everything;
  on each other phone, open the same book and tap Sync now (no need to
  re-join with the key) to pull the common book down. Real-device
  verification remains `MANUAL_DEVICE_VERIFICATION_PENDING` until reported.

### Batch 37 - Rebuilt release APKs after Batch 36

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `5818c21`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 27,923,473 bytes,
  SHA-256 `94E5CB3967E704BFEEEB83AF93EC887AEC209E71348A83A4961648D69C72F9EB`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,145,645 bytes,
  SHA-256 `45FE5823C6DAA2144338D61D51434A927790AFA7C13D9EEBF88AA30C059C074F`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,546,005 bytes,
  SHA-256 `E6BA2FC8C5A90FB76745B2D2198D9BD3C851BF8A5E18EE85A6DC3215153AD66B`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device retest of the Batch 36 fixes (virtual-book join by key, Excel-only
  Settings, Excel export) remains `MANUAL_DEVICE_VERIFICATION_PENDING` until
  reported from a physical phone. No real-device verification is claimed here.

**Commit / push**

- Commit: `88c126dd603eaa2ff261678e0765bcf0af3d037c` (`docs: record rebuilt release APKs (37)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 36 - Virtual-book join visibility/pull fixes; Settings data section reduced to Excel export only

**Diagnosis (from device retest)**

- Joining a virtual book by NAMU key appeared to do nothing until an app
  restart, and the joined book's older entries were then missing.
- The join flow created and activated the new book before its first sync, but
  the My Books screen invalidated its providers fire-and-forget and relied on
  a keyed card that is replaced when the active book changes, so the refresh
  (and the success message) could be lost with the disposed state.
- In `syncNow`, one undecodable/damaged remote record aborted the whole pull,
  leaving the joined book empty even though the other records were fine.
- Excel export ran outside the busy/error wrapper, so a failure was silent,
  and cancelling the system save dialog also gave no feedback.

**Implemented fixes**

- `joinBook` retries the first sync once and returns the fresh registry row
  (Wallet ID + kind) instead of the stale object created before those were
  written.
- `syncNow` now applies remote records one by one. A damaged record is
  counted and reported after everything else has synced (last-synced time is
  not advanced), instead of aborting the pull. Transactions whose entity was
  not applicable yet are retried once within the same sync; a plain
  "local copy is newer" skip is not treated as a failure.
- My Books join now stays on the screen, awaits the refreshed book/active
  providers before reporting, and shows how many transactions were received.
  Even when the first sync reports an error, the book lists refresh
  immediately (no restart needed) and the error is shown with a Sync-now retry.
- Manual Sync now also refreshes the UI when records were pushed.
- Settings data section now contains only: Automatic local backup, Export
  complete Excel workbook, Clear all data. The Excel import and
  create/restore encrypted backup entries (and their callbacks/helpers) were
  removed from Settings; the underlying services remain in the codebase and no
  stored data was deleted. Excel export now runs under the busy/error wrapper,
  validates the generated bytes, and a cancelled/failed save tells the user to
  try Share file.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **191/191 passed** (adds sync-record serialization
  round-trip and damaged-record pull-resilience coverage; joined book now
  asserts the returned Wallet ID).

**Commit / push**

- Commit: `5818c219c3304d815d1476693f86d3e74629a7b6` (`fix: virtual-book join visibility/pull and Excel-only export (36)`)
- GitHub push: confirmed on `origin/development` (same hash).

**Device retest note**

- On the phone that owns the virtual book, open the book once and tap
  Sync now so any older entries that never uploaded are pushed; then join /
  re-open the book on the second phone. Real-device verification remains
  `MANUAL_DEVICE_VERIFICATION_PENDING` until that retest is reported.

### Batch 35C - Rebuilt release APKs after Batch 35B

**Build**

- Ran `flutter build apk --split-per-abi --release` from source `65c5374`.
- No source code changed in this batch; only these verified release artifacts
  and their hashes are recorded.

**Artifacts**

- `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` — 28,054,637 bytes,
  SHA-256 `19D34D44C5A53C19AC12F4D1234751F6673EC643052D89921C97AE94D6EF8C4A`
- `build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` — 26,227,661 bytes,
  SHA-256 `57D77466BC33F58320782F13B824DAB8B9C2736B64BD4F1F4D838242EE75D717`
- `build/app/outputs/flutter-apk/app-x86_64-release.apk` — 29,611,633 bytes,
  SHA-256 `380725D420C61FC37DBE5917207FDB221471EE487355D27541371B4F33143D2A`

**Verification status**

- APKs still use the existing debug signing key and are gitignored. Replace with
  a private keystore before publication.
- Device-only checks remain `MANUAL_DEVICE_VERIFICATION_PENDING`, including
  retesting virtual-book creation with this rebuilt APK and confirming the new
  Settings/Dashboard flows on a physical device. No real-device verification is
  claimed here.

**Commit / push**

- Commit: `57a33d661cc15f0263752bde350f3f573583d50d` (`docs: record rebuilt release APKs (35C)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 35B - Streamlined Dashboard and editable quick spends

**Implemented features**

- Removed the redundant `Quick` and `Add entity` tiles from the dashboard action
  row above Quick spends. No entity, transaction or setting data was deleted.
- Quick spends are now persisted in an additive `quick_spends` table instead of
  being compile-time constants. The original eight everyday spends are seeded
  idempotently once; custom rows can be added, edited and soft-deleted from the
  new `Manage` sheet.
- Each quick spend stores its own icon key, description and amount in integer
  paise. The dashboard tiles show the saved amount (or `Set amount`), and the
  manager can filter by name/description and sort by custom order, amount
  high-to-low, amount low-to-high, or name.
- Tapping a quick spend prefills the transaction form from its stored amount and
  non-recoverable `General` send draft. If the saved amount is changed in the
  form, the quick spend remembers the amount actually used for next time.
- Deleting a shortcut only removes the shortcut; transactions already recorded
  with that description remain in the ledger. Soft deletion also prevents the
  built-in presets from being resurrected by the seed step.
- Backups include `quick_spends`; restore, manifest counts, encrypted backup,
  and `clearAllData` handle the new table. Older backups without the table
  restore normally and are re-seeded on first use.

**Database migrations**

- v14 -> v15 is additive: `quick_spends` table and
  `idx_quick_spends_active` index only. No transaction, entity or ledger table
  is rewritten.
- All amounts remain integer paise; `FinanceService` remains untouched.

**Tests executed**

- `dart format` on all changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **189/189 passed** (new repository CRUD, filter/sort,
  soft-delete, backup round-trip and v14->v15 migration coverage).

**Commit / push**

- Commit: `bec062765eb160611f7ac9d9a1a6aac5f04323a7` (`feat: persist and manage quick spends (35B)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 35A - Streamlined Settings

**Implemented features**

- Settings now shows only the requested entries: edit profile, appearance (system/light/dark),
  language (English/Gujarati/Hindi), payment modes, transaction templates, recurring
  transactions, security (app PIN/biometric unlock), automatic local backup, create encrypted
  backup, restore encrypted backup, export complete Excel workbook, import transactions from
  Excel, clear all data, My books, and About.
- Removed Settings tiles only for local notifications, reminder time, Categories & tags,
  exchange rates, create backup file, restore from backup, CSV export/import, trash, and
  activity log. Their services, screens, saved settings and data remain intact in the app;
  no stored records were deleted.
- No database schema change in this batch.

**Tests executed**

- `dart format` on the changed Dart file: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **183/183 passed**.

**Commit / push**

- Commit: `30eb599da6e65374c2092f657e1d3e4805c0980e` (`chore: streamline settings menu (35A)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 34 - Fix first-call Firestore `permission-denied` on device

**Diagnosis**

- The user installed the release APK and creating a virtual book failed with
  `[cloud_firestore/permission-denied] PERMISSION_DENIED: Missing or insufficient permissions.`
- Verified the live `namu-2026` ruleset through the Firebase Rules REST API: the released
  `cloud.firestore` ruleset is exactly the repo's `firestore.rules` and allows any
  signed-in user on `shared_books/{walletId}` and its `entities`/`transactions`
  subcollections. Redeploying reported the rules already up to date.
- Root cause: on a cold start, the first Firestore request can be evaluated before the
  anonymous Auth token has propagated to the Firestore SDK. Sign-in succeeds, but that
  first read/write is treated as unauthenticated and rejected by the (correct) rules.

**Implemented fix**

- `FirebaseBootstrap.ensureSignedInAnonymously()` now forces an ID token to be available
  and waits for the auth state to settle before reporting the backend ready.
- `FirestoreSyncBackend` wraps every Firestore operation with an authenticated call. If
  the first call still returns `permission-denied`, it re-establishes Auth once and retries
  exactly once rather than surfacing a confusing rules error.
- The UI maps a remaining `permission-denied` to a short retry/reinstall message instead of
  raw plugin text.
- No Firebase console change is needed: Anonymous sign-in and the published rules are
  already correct.

**Tests executed**

- `dart format`: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **183/183 passed**.
- `flutter build apk --split-per-abi --release`: completed; new hashes are recorded in
  **Current state** above. Install the rebuilt APK and retry creating a virtual book.

**Commit / push**

- Commit: `86fefd6` (`fix: wait for Firebase auth token before Firestore calls (34)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 33D - Final virtual-book release artifacts

**Build executed**

- `flutter build apk --split-per-abi --release` completed successfully against the
  `namu-2026` Firebase config and the virtual-book code (`d6ed888`).
- Split APKs are gitignored; hashes are recorded in **Current state** above. The debug
  signing key is still in use, so these are test builds, not Play Store uploads.
- `MANUAL_DEVICE_VERIFICATION_PENDING` still covers real install/share UX and the
  two-phone NAMU key flow; no physical Android device was available in this environment.

**Commit / push**

- Commit: `bae4579` (`docs: record final virtual-book release artifacts (33D)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 33C - Smooth virtual-book sync and key access

**Implemented features**

- On app start and on resume, NAMU now quietly syncs **every joined virtual book**, not
  only the one currently open. Each book is opened in turn, pulled/pushed with the same
  last-write-wins rules, and the originally open book is restored afterwards. A failure
  in one book (for example, offline) never stops the others, and nothing blocks startup.
  The UI refreshes only when records actually changed.
- The book registry no longer changes the active book permanently during this sweep; the
  active-pointer restore is in a `finally` block so a network error leaves the app on the
  book the user had open.
- **Copy NAMU key** is now available from every shared virtual-book row, even when another
  book is open. The key is rebuilt from that book's Wallet ID (registry) and secret
  (secure storage), so the user does not have to switch books first. If this phone has no
  stored secret, the app explains that the owner must resend the key.
- The shared-book engine documentation now describes virtual books and multi-book sync;
  legacy Wallet ID + password sharing remains supported.

**Tests executed**

- `dart format`: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **183/183 passed**, including a new two-book test that verifies
  quiet sync pulls a remote edit into a non-open virtual book, leaves an unrelated virtual
  book untouched, restores the open book, and reconstructs keys for non-open books.

**Commit / push**

- Commit: `d6ed888` (`feat: sync all joined virtual books and copy any book key (33C)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 33B - My books UI: personal vs virtual, create/join with one key

**Implemented features**

- **My books** is now explicitly split into **Personal books** (private to this device)
  and **Virtual books** (shared and synced). Each row shows which kind it is; virtual
  rows show whether they are connected or not connected on this phone.
- The sharing card is virtual-book specific:
  - on a personal book it offers **Create virtual book** / **Join with key** and explains
    that personal books never leave the phone;
  - on a connected virtual book it shows the **single NAMU key** with copy/share actions,
    Wallet ID, last-synced time, **Sync now**, **Show key**, and **Leave book**;
  - on an unconnected virtual book it offers to join again with the key.
- Creating a virtual book shows the generated key immediately in a dialog with copy/share
  actions; the share text explains that the key gives full manage access. Joining needs
  only that one pasted key — no separate password step.
- Per-book menu offers **Copy NAMU key** for shared books, and deleting a virtual book
  warns that other phones keep their copies and the server copy must be deleted in
  Firestore. (33C extends the key action to non-open books.)
- Busy operations show a blocking progress dialog so a flaky network cannot produce
  double submissions; Firebase setup guidance is kept for builds without config.

**Tests executed**

- `dart format`: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **182/182 passed** (no regressions in book, sync, or key tests).

**Commit / push**

- Commit: `f7c68db` (`feat: split personal and virtual books in My books UI (33B)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 33A - Virtual book foundation (kinds, one-string keys, service APIs)

**Implemented features**

- Books now carry an explicit `BookKind`: `personal` (stays on this device) or
  `virtual` (created once, joined by others with one key). The book registry migrates to
  v3: the new `kind` column defaults to `personal`, and every pre-existing book with a
  Wallet ID is backfilled to `virtual`, so earlier shared books keep working unchanged.
  The main app database stays at schema v14 — no ledger data is moved or rewritten.
- Added `BookKeyCodec`: a virtual book's owner shares **one NAMU key**
  (`NAMU1-<wallet>-<base64 secret>`). New virtual books get a random 256-bit secret
  instead of a short remembered password, so a single pasted message is both convenient
  and strong. The Wallet ID is still only the address; the secret is what encrypts data.
  Legacy Wallet ID + password sharing remains supported.
- `SharedBookService` gains `createVirtualBook(name, secret?)`, `joinVirtualBook(key)` and
  `currentBookKey()`. Sharing a book marks it virtual; leaving/stopping sharing returns it
  to personal. Joined books are always virtual. All existing sync guarantees (stable sync
  IDs, encrypted payloads, pull-then-push last-write-wins, tombstones) are unchanged.

**Tests executed**

- `dart format`: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: **182/182 passed**, including new NAMU-key round-trip/validation tests,
  personal-vs-virtual registry tests, and an end-to-end owner-creates → second-phone-joins
  → both-edit virtual book test.

**Commit / push**

- Commit: `4a3b0ca` (`feat: virtual book foundation with kinds and NAMU keys (33A)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 32 - Live sync moved to user-owned project `namu-2026`

**Configuration**

- The user supplied their own Firebase project details (email `dudhatrabhavya880@gmail.com`,
  project `namu-2026`, number `683841245770`). Firebase CLI was re-authenticated with that
  account via the non-interactive paste-a-code flow; `projects:list` confirms the exact project.
- The Cloud Firestore API was enabled, the `(default)` database created in `asia-south1`
  (Mumbai), and `firestore.rules` recompiled and deployed to `namu-2026`.
- `.firebaserc`, `firebase.json`, `android/app/google-services.json` and
  `lib/firebase_options.dart` now point to `namu-2026` (Android app ID
  `1:683841245770:android:5349c73d6aaa45ec014cb3`). Gradle plugin wiring is unchanged.
- The earlier `namu-ledger` project was only the fallback while waiting for these details; no
  app data was in it (no devices had synced). It remains untouched in Firebase as a stale
  workspace project and is no longer referenced by the repo.
- The free-tier Auth config was console-gated, so the user initialized it in the console and
  enabled **Anonymous** sign-in. Re-checked via the Identity Toolkit Admin config API:
  `signIn.anonymous.enabled = true`. The app can now sign in anonymously for live sync.
- Real two-phone verification remains `MANUAL_DEVICE_VERIFICATION_PENDING`.

**Tests executed**

- `flutter analyze`: `No issues found!`
- `flutter test`: `176/176 passed`
- Fresh release split APKs rebuilt against `namu-2026`:
  - `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (27,989,669 bytes),
    SHA-256 `DCA308859B3FBAC1E989ACD9FE5EED52E23FAE30822F6C62BF913CD9D319DB8B`
  - `app-armeabi-v7a-release.apk` (26,228,225 bytes) and `app-x86_64-release.apk`
    (29,612,197 bytes). APKs are gitignored; signing still uses the debug key.

**Commit / push**

- Commit: `7b26c49` (`feat: switch live sync to namu-2026 project (32)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 31 - Firebase project `namu-ledger` wired for live shared-book sync

**Infrastructure / configuration**

- Created dedicated Firebase project `namu-ledger` (display name "NAMU") with the
  already-authenticated Firebase CLI; no other project is touched.
- Enabled the Cloud Firestore API and created the `(default)` Firestore database in
  `asia-south1` (Mumbai), keeping data close to the app's INR user base.
- Deployed `firestore.rules` successfully (compiled + released): anonymous signed-in users
  may only read/write the `shared_books` documents they know the Wallet ID for, and payloads
  stay password-encrypted by the app. `firebase.json` and `firestore.indexes.json` pin the
  deploy config in the repo.
- Installed FlutterFire CLI and ran `flutterfire configure` for Android package
  `com.namuapp.namu`. Generated `lib/firebase_options.dart` and
  `android/app/google-services.json`; Gradle plugin lines were added by the CLI to
  `android/settings.gradle.kts` and `android/app/build.gradle.kts`.
- Per explicit user decision, the generated config (which contains a public Firebase API
  key) is committed to the repo so any clone can build live sync. It is not a credential
  or secret — the book password never leaves the device/server payload encryption.
- Firebase console action still required by a human (Identity Platform/Anonymous sign-in
  cannot be enabled through the APIs available here): open
  https://console.firebase.google.com/project/namu-ledger/authentication/signin/newproviders
  → enable **Anonymous** → Save. Until then the app builds and runs offline; tapping
  Share/Join shows a clear sign-in failure instead of silently doing nothing.
- Real two-phone sync verification remains `MANUAL_DEVICE_VERIFICATION_PENDING`; no physical
  Android device is available in this environment.

**Tests executed**

- `flutter analyze`: `No issues found!`
- `flutter test`: `176/176 passed`
- Fresh release split APKs rebuilt after config (`flutter build apk --release --split-per-abi`):
  - `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (27,989,673 bytes),
    SHA-256 `3EEE5616B4A41106A8143A6BAFC5D90C2AA9D71E5AD0BAA15074E533DAA75350`
  - `app-armeabi-v7a-release.apk` (26,228,229 bytes) and `app-x86_64-release.apk`
    (29,612,201 bytes). APKs are gitignored; release signing still uses the debug key.

**Commit / push**

- Commit: `f55edad` (`feat: wire namu-ledger Firebase project for live sync (31)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 29A - Sync identity foundation (Transaction IDs, Wallet IDs, schema v14)

**Implemented features**

- **Stable Transaction IDs (and Entity IDs):** schema v14 adds a `sync_id` UUID to
  `entities` and `transactions` (unique index, backfilled for existing rows; local
  autoincrement IDs are untouched). Repositories assign IDs on create and preserve them
  on update. This is the global identity shared-book sync matches on across phones.
- `sync_tombstones` table records permanent deletions (purge / entity delete / merge
  source) so shared devices can learn a row is gone instead of resurrecting it.
- `SyncIds` utilities: UUIDv4 sync IDs and human-shareable Wallet IDs
  (`XXXX-XXXX-XXXX`, unambiguous alphabet, forgiving normalization).
- Firebase dependencies added (`firebase_core`, `cloud_firestore`, `firebase_auth`);
  INTERNET permission declared (used only by opt-in sync and live currency rates).

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `164/164 passed` (Wallet ID format/normalization, UUID shape/uniqueness,
  sync ID assignment/preservation, tombstone on purge, sync_id uniqueness).

**Commit / push**

- Commit: `aa4b68b` (`feat: add sync identity foundation with transaction IDs (29A)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 29B - Shared-book sync engine (Firestore, encrypted payloads, last-write-wins)

**Implemented features**

- `SharedBookService` with share / join / stop-sharing / sync-now for the currently open
  book. The Wallet ID addresses the book in Firestore; the book password (kept in secure
  storage, never in SQLite or Firestore) derives the encryption key, so the ID alone
  cannot read data.
- Payloads (entities + transactions, including trash state, categories/tags resolved by
  name, entity groups by name) are ChaCha20-encrypted with PBKDF2-HMAC-SHA256 key
  derivation and HMAC authentication — the same primitives as encrypted backups. A
  verifier document lets a joining phone check the password before downloading.
- Pull-then-push sync with per-record last-write-wins on `updated_at`; trashed
  transactions sync as trash, purged ones as tombstones; settlement allocations are
  reconciled locally after applying remote transactions. Attachment files stay on-device.
- `SyncBackend` abstraction + `FirestoreSyncBackend` (`shared_books/{walletId}` docs with
  `entities`/`transactions` subcollections), anonymous Firebase Auth sign-in, lazy
  Firebase bootstrap that degrades to "not configured" (app stays fully offline) until a
  Firebase project is added via `flutterfire configure`.
- Best-effort auto-sync after local entity/transaction mutations when the open book is
  shared; book registry (v2) stores the Wallet ID per book for display/join bookkeeping.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `172/172 passed` (crypto round-trip/wrong-password/tamper/verifier;
  two-phone integration with a fake backend: share→join mirror with identical sync IDs,
  edit propagation, trash propagation, purge tombstone, wrong-password and unknown-ID
  rejection, stale-edit last-write-wins, no plaintext at rest).

**Commit / push**

- Commit: `eb1615e` (`feat: add shared-book sync engine with encrypted Firestore payloads (29B)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 29C - My Books sharing UI, auto-sync hooks, Firestore rules

**Implemented features**

- **My books → Live shared book card** (for the currently-open book): share with
  Wallet ID + password (confirm field, min length), Wallet ID display with copy/share
  actions and friend-ready instructions, join by Wallet ID + password (creates a mirrored
  local book and opens it), manual Sync now with received/sent counts, last-synced time,
  and stop-sharing (local unlink). Shared books are badged in the book list and their
  Wallet ID can be copied from the book menu.
- Auto-sync: after local edits (repository hooks), on app start, and on resume
  (`AppGate`), refreshing the UI only when something changed. All failures stay silent
  so offline use is never interrupted.
- `firestore.rules` at repo root (anonymous-auth access; payloads stay encrypted with
  the book password) plus in-app Firebase setup steps. A placeholder
  `lib/firebase_options.dart` is replaced by `flutterfire configure`.
- Smooth extras: sync-on-open in My Books, copy/share Wallet ID from anywhere it is
  shown, friendly errors for wrong password / unknown Wallet ID / not configured.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `172/172 passed`.
- `flutter build apk --debug`: succeeded (Firebase plugins link without a configured
  project; sync reports "not setup" gracefully until `flutterfire configure` is run).

**Commit / push**

- Commit: `4bd33b6` (`feat: add sharing UI in My books with Wallet ID flows (29C)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 30 - Quick spend tiles, amount autofocus, Transaction ID on detail

**Implemented features**

- Dashboard gains a **Quick spends** tile row (Lunch, Tea, Groceries, Shoes, Travel,
  Bills, Movie, Medicine). Tapping a tile opens the form prefilled with that description
  against the built-in General entity as a non-recoverable send — small buys never need a
  new contact — and reuses the most recent amount for the same description when one
  exists. Everything remains editable in the form before saving.
- New transaction forms autofocus the amount field (edits unchanged), and draft-prefilled
  amounts (quick spends, templates, Quick Repeat) are fully selected so typing replaces
  them instead of appending.
- Transaction detail shows the stable cross-device **Transaction ID** (short form) with a
  copy button that copies the full ID — the same ID on every phone sharing the book.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `176/176 passed` (preset uniqueness/contents, draft fields and
  last-amount reuse, sync ID short-form behavior).

**Commit / push**

- Commit: `b7b3acc` (`feat: add quick spend tiles and transaction ID row (30)`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 28 - Report wording fix and Quick-entry tile

**Implemented features**

- Fixed inverted Reports hero wording: it used `netPeriodPaise` (sent − received) with
  "received more" text for positive values. The hero now uses cashflow net
  (received − sent), shows a flat icon and balanced/no-transactions wording at zero, and
  best/worst-month subtitles are signed correctly.
- Dashboard gains a **Quick** tile that opens the transaction form against a built-in
  **General** entity (created lazily, reused), so small transactions never require creating
  a contact first.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `156/156 passed` (sent-only sign regression + General entity tests).

**Commit / push**

- Commit: `709beb4` (`fix: correct report cashflow wording and add quick entry tile`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 27 - In-form calculator and Receive quick shortcut

**Implemented features**

- Calculator inside transaction and template amount fields: keypad sheet with live preview
  (+ − × ÷, parentheses, percent, backspace/clear) backed by a pure expression engine;
  evaluations convert to integer minor units (paise/cents/yen) through the same currency
  conversion path, so stored amounts stay exact. Invalid expressions and division by zero
  are rejected in the preview.
- Home-screen quick actions extended with a **Receive entry** shortcut and a Receive button
  on the widget (both open the form pre-set to Receive). Existing Add/Search/Overdue
  shortcuts and unlock-gated routing are unchanged.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `153/153 passed` (3 new calculator tests: precedence/parens/percent,
  invalid-input rejection, keypad sheet returning minor units).
- `flutter build apk --release --split-per-abi --no-pub`: succeeded; arm64 APK copied to
  `build/app/outputs/apk/release/app-arm64-v8a-release.apk` (hash-verified).

**Commit / push**

- Commit: `be44ad7` (`feat: add in-form calculator and Receive quick shortcut`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 26 - App-lock timeout and multiple PIN profiles

**Implemented features**

- Multiple named PIN profiles in secure storage (legacy single PIN migrates to a "Default"
  profile; legacy keys mirror the first profile). Any profile's PIN unlocks the app and becomes
  the active profile; biometric unlock (already present) keeps working. Settings > Security
  can add, rename and delete profiles, with the active profile named in the list.
- App-lock timeout setting (Immediately / 1 / 5 / 15 / 30 minutes in background; default
  remains Immediate for backward compatibility), enforced in the app gate on resume.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `150/150 passed` (5 new tests: legacy migration, add/verify/rename/remove,
  last-profile removal disables PIN, per-profile PIN change, timeout persistence).

**Commit / push**

- Commit: `c5358f2` (`feat: add app-lock timeout and multiple PIN profiles`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 25 - Safe entity merge and per-entity CSV export

**Implemented features**

- Merge duplicate entities (entity menu > Merge duplicate…): transactions (including trashed),
  templates, recurring rules, reminders, phones and activity history move to the target entity;
  empty target fields are filled from the source, notes are combined, unique phones are kept,
  and settlements survive because allocations reference transactions. The target's type/opening
  balance are kept to avoid double-counting, and the source row is deleted only after the move.
  Invalid merges (same entity, missing entity) are rejected.
- Per-entity CSV export from the entity menu, using the same period picker as Excel/PDF
  statements. Duplicate-entry warnings, remaining-balance preview in the transaction form,
  biometric lock, and home-screen shortcuts/widget from earlier batches were re-verified
  as already present.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `145/145 passed` (3 new tests: merge moves + settlements preserved,
  merge guards, per-entity CSV scoping).

**Commit / push**

- Commit: `a2e7e83` (`feat: add safe entity merge and per-entity CSV export`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 24 - Entity groups and multiple phone numbers

**Implemented features**

- Entity groups (schema v13): preset Family/Friends/Customers/Suppliers plus custom groups,
  assignable in the entity form (with inline group creation), filterable in the entity list,
  and shown on entity profiles. Groups are backed up/restored with the ledger.
- Multiple phone numbers per entity: dynamic phone fields in the form, stored in
  `entity_phones`, searched by any number, mirrored from the legacy primary phone on migration,
  and displayed on the profile. The primary `phone` column remains the first number for
  compatibility.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `142/142 passed` (5 new tests: preset seeding, group assignment/filter,
  multi-number storage/search/update, legacy phone, v12->v13 migration).

**Commit / push**

- Commit: `196c174` (`feat: add entity groups and multiple phone numbers`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 23 - Multiple currencies (INR default, live rates)

**Implemented features**

- Transactions can be entered in USD, EUR, GBP, AED, JPY, AUD, CAD or SGD (INR remains the
  default and canonical storage currency). Schema v12 adds `currency_code`,
  `original_amount_minor` and a `currency_rate_micro` snapshot; `amount_paise` always stores
  canonical INR paise converted at entry time, so every existing balance/report stays correct.
- Live rates are fetched best-effort over HTTPS (no API key), cached on-device in settings,
  and refreshed from Settings > Exchange rates; bundled fallback rates cover first use and
  offline periods. The form shows the live INR equivalent while typing, and the remaining
  balance for the chosen entity (to get / to repay / net) under the entity selector.
- Currency filter in transaction filters; currency/original/rate columns in Excel, CSV and
  PDF exports; Excel/CSV import parses them back. Templates store INR (foreign templates are
  out of scope); Quick Repeat carries currency fields.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `137/137 passed` (9 new currency tests: conversion rounding, rate parsing,
  cache fallback, foreign storage, filter, v11->v12 migration, backup preservation).
- Live rate fetching itself needs a real device/network check:
  `MANUAL_DEVICE_VERIFICATION_PENDING`.

**Commit / push**

- Commit: `7161af0` (`feat: add multiple currencies with live INR rates`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 22 - Fix rupee-symbol mojibake and font fallbacks

**Implemented features**

- Fixed garbled currency text: `AppConstants.currencySymbol` contained mojibake
  (`â‚¹`, U+00E2 U+201A U+00B9) instead of `₹` (U+20B9), so every formatted amount showed
  gibberish. It now uses the ASCII-safe `'\u20B9'` escape (verified at byte level), and
  amount parsing strips the same escape. A repo-wide byte scan confirms no other file
  contains mojibake sequences.
- Theme now declares font fallbacks (`Noto Sans Devanagari`, `Noto Sans Gujarati`, `Roboto`)
  after the bundled Latin Noto Sans, so ₹ and Hindi/Gujarati glyphs render consistently.
- Segmented obligation labels no longer squeeze/overflow on narrow screens.
- Rebuilt the arm64-v8a release APK at `build/app/outputs/apk/release/app-arm64-v8a-release.apk`.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `128/128 passed` (money tests now assert the real `₹` symbol), plus a
  byte-level check that the source contains only the ASCII escape.
- `flutter build apk --release --split-per-abi --no-pub`: succeeded; copied arm64 APK to
  `build/app/outputs/apk/release/` with matching SHA-256.

**Commit / push**

- Commit: `49db8a4` (`fix: repair garbled rupee symbol and font fallbacks`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 21 - Final Send/Receive obligation options (two-option UI)

**Implemented features**

- The transaction form now shows exactly two mandatory options for the selected direction
  (no third option, no unset state, no mixing): Send offers **Recoverable** ("I expect to get
  this money back.") and **Non-recoverable** ("I do not expect to get this money back.");
  Receive offers **Non-repayable** ("I do not need to return this money.") and **Repayable**
  ("I need to return this money."). The same two-option control is used in template and
  recurring forms, and transaction detail shows the exact option wording.
- Defaults stay backward-compatible: new sends default to Recoverable, new receives to
  Non-repayable, and editing/templates/Quick Repeat carry each transaction's stored option.
  All financial behavior, settlement, migration, import/export and backup rules from
  Batch 7 remain unchanged (schema stays v11; no new migration).

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `128/128 passed` (2 new widget tests pump the real form in both directions
  and assert only the relevant pair of options, exact descriptions, and due-date reveal).
  Existing obligation/settlement/migration/backup suites continue to cover all four
  combinations and both-direction outstanding/overdue calculations.

**Commit / push**

- Commit: `c1fb163` (`feat: use exact two-option send and receive obligation choices`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 20 - Phase 5D (accessibility semantics)

**Implemented features**

- Money amounts expose spoken rupee labels (including "minus" for negatives) instead of raw
  digit strings.
- Transaction direction icons carry Sent/Received semantics, and all four charts (monthly
  sent/received, daily activity, payment-mode donut, aging buckets) expose concise text
  summaries for screen readers instead of being silent graphics.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `126/126 passed` (3 new widget semantics tests).

**Commit / push**

- Commit: `d3a533d` (`feat: add accessibility semantics for amounts and charts`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 19 - Phase 5C (Android shortcuts + home widget)

**Implemented features**

- Static Android app shortcuts (Add entry, Search, Overdue) via `namu://` deep links handled
  natively and routed in Dart after unlock (PIN-gated routes wait for unlock).
- Home-screen widget showing net balance, amount to get back, amount to repay and overdue
  total, refreshed from a local JSON snapshot on startup/resume, with an accessible spoken
  summary and tap targets for Home and Add entry.
- Debug APK builds successfully with the new Kotlin widget provider, layouts and resources.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `123/123 passed` (2 new tests: deep-link parsing, widget-state encoding).
- `flutter build apk --debug --no-pub`: succeeded.

**Commit / push**

- Commit: `9dc2425` (`feat: add Android shortcuts and home screen widget`)
- GitHub push: confirmed on `origin/development` (same hash).

**Manual device verification pending**

- Real-device shortcut long-press behavior, widget placement/refresh and TalkBack pass remain
  `MANUAL_DEVICE_VERIFICATION_PENDING`.

### Batch 18 - Phase 5B (English/Hindi/Gujarati localization, chrome)

**Implemented features**

- Persisted language setting (English/Hindi/Gujarati) with a Settings > Appearance picker.
  Bottom-navigation labels and the Entities/Transactions/Reports/Settings titles plus the
  primary "Add entry"/"Add entity" actions follow the chosen language immediately.
  Unknown or missing codes fall back to English. Domain content (names, notes typed by the
  user) is never translated.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `121/121 passed` (3 new tests: string catalogs, fallback, persistence).

**Commit / push**

- Commit: `063dc5e` (`feat: add English Hindi Gujarati interface language`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 17 - Phase 5A (multiple books)

**Implemented features**

- Multiple ledger books, each in its own SQLite database file tracked by a small registry
  database. The default "Personal" book reuses the original `namu.db`, so existing installs
  upgrade with no data movement. Create, rename, switch and delete books from
  Settings > My books; deleting the active book falls back to the default. The last-active
  book reopens at startup, and backups always cover the currently open book.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `118/118 passed` (4 new book tests: default file reuse, isolation/switching,
  rename + default protection, active-book deletion fallback).

**Commit / push**

- Commit: `a388628` (`feat: add multiple ledger books`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 16 - Phase 4D (encrypted backup)

**Implemented features**

- Password-protected backups (`NAMUENC1` format): PBKDF2-HMAC-SHA256 key derivation
  (100k iterations, random salt), ChaCha20 encryption (random nonce) and an
  encrypt-then-MAC HMAC-SHA256 tag, verified in constant time before decryption. Wrong
  passwords and tampered files are rejected without touching current data.
- Settings gains Create encrypted backup (password + confirmation, minimum 8 characters)
  and Restore encrypted backup (password prompt, then the normal validated restore with a
  pre-restore safety backup). The password is never stored by the app.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `114/114 passed` (4 new tests: PBKDF2 and ChaCha20 published vectors,
  round-trip/tamper/wrong-password rejection, full encrypted restore).

**Commit / push**

- Commit: `30842b5` (`feat: add password-encrypted backups`)
- GitHub push: confirmed on `origin/development` (same hash).

**Manual device verification pending**

- Real-device encrypted backup save/share/restore flows remain
  `MANUAL_DEVICE_VERIFICATION_PENDING`.

### Batch 15 - Phase 4C (scheduled local backup)

**Implemented features**

- Optional automatic local backup (Settings toggle, off by default): at app startup, when at
  least seven days have passed since the last recorded backup, NAMU writes a dated backup into
  app-private storage, keeps only the newest five automatic backups, and records the time.
  Failures never block startup. Manual backups reset the schedule via the existing
  last-backup timestamp.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `110/110 passed` (3 new tests: due logic, toggle persistence, no-op cases).

**Commit / push**

- Commit: `7488771` (`feat: add scheduled automatic local backup`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 14 - Phase 4B (duplicate warnings + audit log viewer)

**Implemented features**

- Transaction form warns before saving when a live entry with the same entity, direction,
  amount and date (and matching/empty description) already exists, with a "Save anyway"
  confirmation. Trashed entries and the entry being edited are excluded.
- Settings > Activity log is a read-only viewer over the existing append-only audit trail,
  with local text search over actions/descriptions.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `107/107 passed` (2 new tests: duplicate matching/exclusions, audit ordering).

**Commit / push**

- Commit: `9a377bf` (`feat: add duplicate warnings and audit log viewer`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 13 - Phase 4A (trash / undo)

**Implemented features**

- Deleting transactions (single or bulk) now moves them to trash via an additive
  `transactions.deleted_at` column (schema v11). Trashed entries are excluded from lists,
  counts, entity ledgers, dashboard, overdue, reports and settlements — their allocations stay
  stored but inactive — while attachment files are preserved.
- Settings > Trash lists deleted entries with restore and delete-forever actions, plus
  empty-trash. Restore reconciles settlement allocations; purge removes the row (cascading
  allocations) and returns attachment files for deletion. Backup/restore preserves trash state.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `105/105 passed` (5 new trash tests + updated bulk semantics).

**Commit / push**

- Commit: `e6a8be0` (`feat: move deleted transactions to trash with restore`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 12 - Phase 3B (cashflow insights + custom-period entity statements)

**Implemented features**

- Reports gains a Cashflow insights card: net cashflow (received − sent), strongest/weakest
  month, average monthly net, send/receive counts and largest entry — all derived in
  `ReportData` from the same period-filtered rows as every other figure.
- Entity Excel/PDF exports now ask for a statement period first (All time, Last 30 days,
  This month, or a custom range). The exported rows and totals are limited to that period,
  the period is printed on the statement, and all-time ledger figures remain labelled as such.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `100/100 passed` (3 new tests: cashflow derivations, inclusive period
  filtering, period Excel/PDF generation).

**Commit / push**

- Commit: `3cf8e84` (`feat: add cashflow insights and period entity statements`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 11 - Phase 3A (saved report filters + CSV import/export)

**Implemented features**

- Named saved report filters stored locally in settings (JSON): save the current preset/custom
  range + entity-type filter from Reports, re-apply with one tap, delete via the chip. Saving
  the same name replaces it. Relative presets keep their meaning when re-applied.
- CSV export/import for transactions with the same columns, obligation flags, due dates and
  duplicate-skip behavior as Excel. A dependency-free CSV parser handles quoted commas,
  doubled quotes and CRLF. Excel and CSV imports now share one validated row importer.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `97/97 passed` (5 new tests: saved-filter model/storage, CSV parse/build,
  CSV transaction round-trip).

**Commit / push**

- Commit: `ccdb305` (`feat: add saved report filters and CSV import/export`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 10 - Phase 2H (attachment viewer improvements)

**Implemented features**

- Dedicated full-screen attachment viewer opened from transaction detail: file name, size,
  date and type header; pinch-zoomable images with previous/next paging and position indicator;
  corrupt images fall back to a clear error state.
- Documents are offered through the system share/save sheets (with correct MIME types) instead
  of an instant share with no context. Images can also be shared or saved as a copy.
- Missing files show an explicit unavailable state with share/save disabled.
- Attachment rows now show size and date under the file name.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `92/92 passed` (4 new viewer tests: MIME typing, missing-file state,
  document handling, multi-file paging).

**Commit / push**

- Commit: `5b40aa7` (`feat: add full-screen attachment viewer`)
- GitHub push: confirmed on `origin/development` (same hash).

**Manual device verification pending**

- Real-device image zoom, share/save sheets and document handling remain
  `MANUAL_DEVICE_VERIFICATION_PENDING`.

### Batch 9 - Phase 2G (bulk actions)

**Implemented features**

- Transactions list gains a selection mode (app-bar checklist icon or long-press): checkboxes,
  select-all-visible, tap-to-toggle, and a bottom action bar.
- Bulk actions: set/clear category, add a tag (duplicate-safe), export the selected entries to
  Excel via the existing save/share sheet, and delete selected entries with a confirmation
  showing count and total. Deletion runs in one database transaction, removes attachment files
  after commit, cascades settlement allocations, and writes audit-log entries.
- Category/tag bulk changes never affect money or balances.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `88/88 passed` (4 new bulk-action tests).

**Commit / push**

- Commit: `0ed92f9` (`feat: add bulk actions for transactions`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 8 - Phase 2F (global search)

**Implemented features**

- Home search icon opens one offline global search across people/businesses, transactions and
  templates, grouped into sections with capped result counts.
- Entities match name, phone and email. Transactions match entity, notes, location, category,
  tags, payment mode, obligation labels (e.g. "borrowed payable"), exact amount (e.g. `1,000`),
  transaction reference and DD-MM-YYYY display dates. Templates match their existing fields.
- Tapping a hit opens the existing entity profile, transaction detail or template detail; no
  separate balances are computed in the search UI.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `84/84 passed` (4 new global-search tests).

**Commit / push**

- Commit: `12a3d28` (`feat: add offline global search`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 7 - Financial obligations (repayable / non-repayable, both directions)

**Implemented features**

- Send transactions ask "Expect repayment?": recoverable sends remain receivable principals
  (allocations, due dates, overdue); non-recoverable sends are gifts/expenses and cannot receive
  repayment allocations.
- Receive transactions ask "Need to repay?": repayable receives are borrowed-money payables
  (due dates, overdue, remaining payable); non-repayable receives are ordinary income and are
  never counted as payables.
- Settlement now works in both directions with a separate additive `payable_allocations` table:
  non-recoverable sends repay repayable receives (partial/multiple/full, FIFO oldest-first,
  manual linking, reversal, same-entity and over-allocation checks). Receivable allocations
  keep their existing behavior, except borrowed (repayable) receives can no longer also settle
  a receivable, and recoverable sends can no longer also repay a payable — preventing
  double-counting. Editing/deleting linked transactions trims or removes invalid allocations.
- `FinanceService` remains the single arithmetic source: receivable/payable principal
  outstanding, net obligation, non-repayable receives, unallocated repayment sends, and
  both-direction overdue/aging. Legacy net balance is preserved for existing data (linked
  payable repayments are added back so a repaid borrowing settles).
- UI integration: transaction form/detail/list/filter (new Obligation filter), entity profile,
  dashboard recovery cards, Reports receivables/payables, Overdue screen (direction filter and
  separate receivable/payable summaries), templates, Quick Repeat drafts and recurring rules.
- Excel export/import and PDF statements carry obligation labels, due/expected dates and
  receivable/payable outstanding. Import also fixes DD-MM-YYYY date parsing (previously the ISO
  parser misread export dates). Backup/restore includes payable allocations with validation;
  older backups without the new fields restore as non-repayable.

**Database migrations**

- v9 -> v10 is additive: `transactions.is_repayable`, `transaction_templates.is_repayable`,
  `recurring_rules.is_repayable` (all default 0 = non-repayable; old receives are never inferred
  to be loans), new `payable_allocations` table, and indexes
  (`idx_transactions_repayable`, `idx_payable_alloc_payable`, `idx_payable_alloc_repayment`).
  No existing transaction, receivable allocation or balance is rewritten.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `80/80 passed` (15 new obligation tests cover both-direction settlement,
  FIFO/manual/reversal, over-allocation and entity matching, edit/delete reconciliation,
  overdue in both directions, dashboard/report totals, templates/recurring/Quick Repeat,
  v9->v10 migration, new/older backup restore, and Excel round-trip).

**Commit / push**

- Commit: `5039e21` (`feat: support repayable and non-repayable transactions`)
- GitHub push: confirmed on `origin/development` (same hash).

**Known limitations**

- Opening balances are not repayable principals; they remain part of the legacy net balance and
  recoverable-outstanding figures exactly as before.
- Recurring repayable receives are generated without a transaction due date (recurring rules
  have no due-date fields); the transaction form still supports due dates.

**Manual device verification pending**

- `MANUAL_DEVICE_VERIFICATION_PENDING` remains for all real-device checks (install, permissions,
  camera/gallery, notifications, contact import, share/open).

### Batch 6 - Phase 2E (local contact import)

**Implemented features**

- Entities > Contacts icon opens a local contact picker. Android asks for `READ_CONTACTS` only
  when the user opens this screen; no other platform requests contact access.
- Device contacts are listed with name, phone and email, with search and multi-select. The user
  chooses which contacts to import and whether they become people or businesses.
- Import copies only name, phone and email into local entities. Opening balance, credit limit,
  address, notes and all financial history are never imported.
- Existing entities with the same name and type are skipped, as are duplicate names within the
  selection, so importing twice does not create silent duplicates.
- Nothing is uploaded; there remains no internet permission or network code.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `65/65 passed` (adds contact parsing/deduplication, local method-channel behavior,
  duplicate-safe entity import and no-financial-fields coverage).
- `flutter build apk --debug --no-pub`: succeeded (Kotlin contact channel and manifest compile).

**Commit / push**

- Commit: `ac6da75` (`feat: add local contact import`)
- GitHub push: confirmed on `origin/development` (same hash).

**Manual device verification pending**

- Real-device contact permission prompt, grant/deny flow and selected-contact import UX.

### Batch 5 - Phase 2D (transaction templates and Quick Repeat)

**Implemented features**

- Manual template creation from Settings > Transaction templates (also reachable from the
  Transactions app bar). Templates capture name, entity, type, amount (paise), payment mode key,
  default time, recoverability, due/expected dates, category, tags, notes and location.
- Create a template from an existing transaction via the transaction detail menu. No attachment,
  settlement allocation or old transaction id is copied.
- Template list with case-insensitive search across name, entity, category, tag, note, location and
  payment mode. Template detail acts as a preview of all saved inputs.
- Edit, rename, duplicate, delete and use-template actions. Using a template opens the transaction
  form prefilled with a fresh editable draft; nothing is recorded until the user saves.
- Quick Repeat on transaction detail opens a new independent transaction with today's date and
  editable amount, entity, type, payment mode, category, tags, notes, location and dates. It never
  reuses a transaction id, file attachment or repayment allocation, and requires an explicit save.

**Database migrations**

- v8 -> v9 is additive: `transaction_templates` and `template_tags` tables plus indexes
  (`idx_transaction_templates_name`, `idx_transaction_templates_entity`, `idx_template_tags_tag`).
- No balance column, transaction row or recurring row is changed. No calculated balance is stored.
- Backup/restore exports template tables and counts; older backups without the new keys restore
  cleanly. Restore skips orphan template rows/links and clears invalid category references.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `62/62 passed` (adds v8->v9 migration, template CRUD/search/rename/duplicate,
  create-from-transaction, Quick Repeat independence, backup/older-backup and relationship
  validation coverage).

**Commit / push**

- Commit: `7e58a07` (`feat: add transaction templates and quick repeat`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 4 - Phase 2C (recurring transactions)

**Implemented features**

- Local recurring transaction rules (repeat entries): daily/weekly/monthly/yearly/custom interval,
  start date, optional end date, next due date, active/pause/resume, edit, delete, and occurrence
  history.
- Rule captures entity, transaction type (send/receive), amount (paise), payment mode key (built-in
  or custom), category, tags, notes/location, and recoverable flag for sends.
- Due handling is local-only and idempotent: missed due dates create pending occurrences (no
  duplicates). Rules can auto-create transactions or require manual confirmation per occurrence.
- App startup performs a best-effort local due check (no blocking, no cloud). Settings includes a
  Recurring transactions screen for review/generate/skip/process-due actions.

**Database migrations**

- v7 -> v8 is additive: `recurring_rules`, `recurring_rule_tags`, `recurring_occurrences` tables +
  indexes (`idx_recurring_rules_next`, `idx_recurring_rules_entity`, `idx_recurring_occurrences_rule`).
- Existing data unchanged. Backup/restore includes recurring tables and restores them after
  entities/transactions/tags; older backups missing these tables restore gracefully.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `57/57 passed` (adds recurring migration v6->v8, due-occurrence/idempotent
  generation, auto-create no-duplicates, backup/restore coverage).

**Commit / push**

- Commit: `61b94ae` (`feat: add recurring transactions`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 3 - Phase 2B (custom payment modes)

**Implemented features**

- Custom (user-defined) payment modes can be created/deleted from Settings > Payment modes and
  created inline from the transaction form. Built-in modes remain available.
- Transactions store the selected mode as a text key (`payment_mode` column, existing schema);
  built-in modes use enum keys, custom modes use the saved name. Existing rows remain valid.
- Transaction form, filter sheet, list/detail labels, reports/dashboard grouping, Excel/PDF export,
  and Excel import support custom mode keys/labels. Import resolves/creates custom modes when needed.
- Deleting a custom mode does not change existing transactions or balances.

**Database migrations**

- v6 -> v7 is additive: `payment_modes` table + `idx_payment_modes_name` index.
- No transaction table rewrite; existing `transactions.payment_mode` values remain compatible.
- Backup/restore includes `payment_modes` (compatible with older backups missing the table).

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `53/53 passed` (adds custom payment mode CRUD/filter/backup-restore preservation and v5->v7 migration coverage).

**Commit / push**

- Commit: `73006d8` (`feat: add custom payment modes`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 2 — Phase 2A start (categories, tags, organization filters)

**Implemented features**

- Optional transaction categories (one per entry) and tags (many per entry).
- Categories/tags are user-managed (create/rename/archive/delete) from Settings and from the
  transaction form pickers; deleting a label never changes money or balances.
- Transaction form, detail, list chips, and filter sheet support category/tag selection and filtering.
- Transaction search now matches category and tag names in addition to existing fields.
- Excel export/import now carries Category/Tags columns (import auto-creates missing labels).

**Database migrations**

- v5 → v6 is additive: `categories`, `tags`, `transaction_tags` tables; `transactions.category_id`;
  indexes `idx_transactions_category`, `idx_transaction_tags_tag`.
- Existing rows remain valid (uncategorized/untagged). Backup/restore now includes the new tables.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `52/52 passed` (includes new organization + v5→v6 migration/backup-restore coverage).

**Commit / push**

- Commit: `a54dbb32f530b459d5693ec9de9a58887fb088a9` (`feat: add transaction categories and tags`)
- GitHub push: confirmed on `origin/development` (same hash).

### Batch 1 — Phase 1.2 completion (overdue, aging, credit limits)

**Implemented features**

- Allocation-aware recoverable exposure: only active recoverable SENDs with positive
  remaining amount are receivables; fully settled and non-recoverable sends are excluded.
- Four aging buckets (`Not Due`, `0–30`, `31–60`, `61+`) computed against remaining paise.
- `due_date` takes precedence; `expected_return_date` is a fallback and a review warning.
- Home/Reports overdue summaries, aging chart, entity ranking and oldest overdue list.
- Dedicated Overdue screen with entity/type/date/amount/aging/due-status filters and sorting.
- Entity profile: original recoverable, total repaid, remaining outstanding, overdue,
  upcoming due, aging breakdown, oldest overdue, expected-return warnings and credit status.
- Optional per-entity soft credit limit with available/exceeded amounts.
- Credit-limit warning requires acknowledgement ("Continue anyway") before a recoverable
  send is saved; it never blocks the transaction.
- Riverpod providers watch `dataRevisionProvider`; all arithmetic stays in `FinanceService`.

**Database migrations**

- v4 → v5 is additive: `entities.credit_limit_paise`, `idx_entities_credit_limit`,
  `idx_transactions_due_date`, `idx_transactions_expected_return_date`.
- Existing rows are preserved and get `NULL` credit limit (= no limit).
- Backup/restore preserves credit limits, due/expected-return dates and repayment links.

**Tests executed**

- `dart format` on changed Dart files: completed.
- `flutter analyze`: `No issues found!`
- `flutter test`: `45/45 passed` (28 prior tests + 17 Phase 1.2 tests).

**Commit / push**

- Commit: `219fc01e2a86c0eb5e998803f0106614477803bc` (`feat: complete phase 1.2 overdue, aging and credit limits`)
- GitHub push: succeeded to `origin/development` (verified with `git ls-remote`: same hash)

**Known issues**

- No physical Android device is connected, so on-device install/camera/notification checks
  are not yet verified.
- Release APKs are stale and were not rebuilt in this batch.

## Pending features

- **Phase 2:** complete (categories/tags, custom payment modes, recurring transactions,
  templates/quick repeat, local contact import, financial obligations, global search,
  bulk actions, attachment viewer).
- **Phase 3:** complete (saved report filters, CSV import/export, cashflow insights,
  custom-period entity statements).
- **Phase 4:** complete (trash/undo, duplicate warnings, audit log viewer, scheduled local
  backup, encrypted backup).
- **Phase 5:** complete in code (multiple books, EN/HI/GU chrome localization, Android
  shortcuts + widget, accessibility semantics). A real-device TalkBack/text-scaling pass
  remains under manual verification below.

## Conventions

- Never force-push.
- Never commit secrets, signing keys, `.env` files, local databases, personal data or
  generated sensitive backups.
- Each verified batch is formatted, analyzed, tested, committed and pushed separately.


## Manual device verification pending (not fully tested)

- Camera/gallery attachment capture and file viewing on a real Android device.
- Local contact permission prompt and selected-contact import on a real Android device.
- Local notification/reminder behavior and scheduled reminder delivery.
- Real-device install/permissions UX and share/open flows.
- Android shortcuts long-press, home-widget placement/refresh, TalkBack pass, multiple-book
  switching and language switching on a real Android device.
