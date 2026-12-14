# NAMU development progress

## Current state

- Branch: `development` (created from `main` without discarding existing uncommitted work)
- Database schema: **v5**
- Analyzer: clean
- Test suite: **45/45 passing**
- App remains fully offline; all money is integer paise; all dates are local calendar dates.

## Batches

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

- **Phase 2:** categories/tags, recurring transactions, templates/quick repeat, custom
  payment modes, contact picker, global search, bulk actions, attachment viewer improvements.
- **Phase 3:** advanced outstanding/cashflow reports, saved report filters, CSV import/export,
  custom-period entity statements.
- **Phase 4:** trash/undo, duplicate warnings, audit log, scheduled local backup,
  encrypted backup.
- **Phase 5:** multiple books, English/Hindi/Gujarati localization, Android shortcuts/widgets,
  accessibility improvements.

## Conventions

- Never force-push.
- Never commit secrets, signing keys, `.env` files, local databases, personal data or
  generated sensitive backups.
- Each verified batch is formatted, analyzed, tested, committed and pushed separately.
