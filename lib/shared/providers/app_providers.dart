import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/database/app_database.dart';
import '../../core/services/contact_picker_service.dart';
import '../../core/services/finance_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/security_service.dart';
import '../../features/activity/data/activity_log_repository.dart';
import '../../features/books/data/books_repository.dart';
import '../../features/dashboard/data/dashboard_repository.dart';
import '../../features/dashboard/data/quick_spend_repository.dart';
import '../../features/dashboard/data/quick_spends.dart';
import '../../features/entities/data/contact_import_repository.dart';
import '../../features/entities/data/entity_repository.dart';
import '../../features/reminders/data/reminder_repository.dart';
import '../../features/reports/data/overdue_repository.dart';
import '../../features/reports/data/report_repository.dart';
import '../../features/search/data/global_search_repository.dart';
import '../../features/settings/data/settings_repository.dart';
import '../../features/sync/data/firestore_sync_backend.dart';
import '../../features/sync/data/shared_book_service.dart';
import '../../features/transactions/data/transaction_repository.dart';
import '../../features/transactions/data/organization_repository.dart';
import '../../features/transactions/data/payment_mode_repository.dart';
import '../../features/transactions/data/recurring_repository.dart';
import '../../features/transactions/data/settlement_repository.dart';
import '../../features/transactions/data/template_repository.dart';
import '../models/payable_allocation.dart';
import '../models/receivable_allocation.dart';
import '../models/recurring_rule.dart';
import '../models/settlement_summary.dart';
import '../models/app_settings.dart';
import '../models/book.dart';
import '../models/enums.dart';
import '../models/filters.dart';
import '../models/global_search.dart';
import '../models/ledger_entity.dart';
import '../models/ledger_transaction.dart';
import '../models/overdue.dart';
import '../models/organization.dart';
import '../models/payment_reminder.dart';
import '../models/report_data.dart';
import '../models/transaction_template.dart';

// --------------------------------------------------------------------------
// Infrastructure
// --------------------------------------------------------------------------

final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => AppDatabase.instance,
);

/// Pure money arithmetic. Kept as a provider so screens and tests can all use
/// the same implementation instead of duplicating balance formulas.
final financeServiceProvider = Provider<FinanceService>(
  (ref) => FinanceService.instance,
);

final booksRepositoryProvider = Provider<BooksRepository>(
  (ref) => BooksRepository(),
);

final booksProvider = FutureProvider<List<LedgerBook>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(booksRepositoryProvider).all();
});

final activeBookProvider = FutureProvider<LedgerBook>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(booksRepositoryProvider).activeBook();
});

final activityLogRepositoryProvider = Provider<ActivityLogRepository>(
  (ref) => ActivityLogRepository(ref.watch(appDatabaseProvider)),
);

final Provider<EntityRepository> entityRepositoryProvider =
    Provider<EntityRepository>((ref) {
      final repository = EntityRepository(
        ref.watch(appDatabaseProvider),
        ref.watch(activityLogRepositoryProvider),
      );
      // Auto-sync best-effort after edits when the open book is shared. Read
      // lazily at call time so provider construction order cannot cycle.
      repository.onDataMutated = () {
        unawaited(
          Future<void>.microtask(
            () => ref.read(sharedBookServiceProvider).trySyncQuietly(),
          ),
        );
      };
      return repository;
    });

final contactPickerServiceProvider = Provider<ContactPickerService>(
  (ref) => ContactPickerService(),
);

final contactImportRepositoryProvider = Provider<ContactImportRepository>(
  (ref) => ContactImportRepository(ref.watch(entityRepositoryProvider)),
);

final Provider<TransactionRepository> transactionRepositoryProvider =
    Provider<TransactionRepository>((ref) {
      final repository = TransactionRepository(
        ref.watch(appDatabaseProvider),
        ref.watch(activityLogRepositoryProvider),
      );
      repository.onDataMutated = () {
        unawaited(
          Future<void>.microtask(
            () => ref.read(sharedBookServiceProvider).trySyncQuietly(),
          ),
        );
      };
      return repository;
    });

final organizationRepositoryProvider = Provider<OrganizationRepository>(
  (ref) => OrganizationRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(activityLogRepositoryProvider),
  ),
);

/// Live shared-book sync (opt-in per book; see My books). Uses Firestore
/// when configured, otherwise every operation reports "not configured" and
/// the app keeps working fully offline.
final Provider<SharedBookService> sharedBookServiceProvider =
    Provider<SharedBookService>(
      (ref) => SharedBookService(
        database: ref.watch(appDatabaseProvider),
        settings: ref.watch(settingsRepositoryProvider),
        entities: ref.watch(entityRepositoryProvider),
        transactions: ref.watch(transactionRepositoryProvider),
        organization: ref.watch(organizationRepositoryProvider),
        books: ref.watch(booksRepositoryProvider),
        backend: FirestoreSyncBackend(),
      ),
    );

final paymentModeRepositoryProvider = Provider<PaymentModeRepository>(
  (ref) => PaymentModeRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(activityLogRepositoryProvider),
  ),
);

final recurringRepositoryProvider = Provider<RecurringRepository>(
  (ref) => RecurringRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(activityLogRepositoryProvider),
  ),
);

final globalSearchRepositoryProvider = Provider<GlobalSearchRepository>(
  (ref) => GlobalSearchRepository(
    ref.watch(entityRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(templateRepositoryProvider),
  ),
);

final templateRepositoryProvider = Provider<TemplateRepository>(
  (ref) => TemplateRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(activityLogRepositoryProvider),
  ),
);

final quickSpendRepositoryProvider = Provider<QuickSpendRepository>((ref) {
  final repository = QuickSpendRepository(ref.watch(appDatabaseProvider));
  // Auto-sync best-effort after quick-spend edits when the open book is
  // shared, so created/renamed/deleted items reach every other phone.
  repository.onDataMutated = () {
    unawaited(
      Future<void>.microtask(
        () => ref.read(sharedBookServiceProvider).trySyncQuietly(),
      ),
    );
  };
  return repository;
});

final quickSpendsProvider =
    FutureProvider.family<List<QuickSpend>, QuickSpendListArgs>((
      ref,
      args,
    ) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(quickSpendRepositoryProvider)
          .all(query: args.query, sort: args.sort);
    });

final settlementRepositoryProvider = Provider<SettlementRepository>(
  (ref) => SettlementRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(activityLogRepositoryProvider),
  ),
);

final overdueRepositoryProvider = Provider<OverdueRepository>(
  (ref) => OverdueRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(settlementRepositoryProvider),
  ),
);

final reminderRepositoryProvider = Provider<ReminderRepository>(
  (ref) => ReminderRepository(
    ref.watch(appDatabaseProvider),
    NotificationService.instance,
  ),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(appDatabaseProvider)),
);

final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => DashboardRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(entityRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(overdueRepositoryProvider),
  ),
);

final reportRepositoryProvider = Provider<ReportRepository>(
  (ref) => ReportRepository(
    ref.watch(entityRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(overdueRepositoryProvider),
  ),
);

/// Every successful data mutation bumps this counter and all read providers
/// that watch it recompute from SQLite. There is no stale cached balance.
final dataRevisionProvider = NotifierProvider<DataRevisionNotifier, int>(
  DataRevisionNotifier.new,
);

class DataRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

// --------------------------------------------------------------------------
// Settings + lock
// --------------------------------------------------------------------------

final appSettingsProvider =
    AsyncNotifierProvider<AppSettingsNotifier, AppSettings>(
      AppSettingsNotifier.new,
    );

final pinProfilesProvider = FutureProvider<List<PinProfile>>((ref) async {
  ref.watch(dataRevisionProvider);
  try {
    return await SecurityService.instance.profiles();
  } catch (_) {
    return const [];
  }
});

class AppSettingsNotifier extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() async {
    final repo = ref.read(settingsRepositoryProvider);
    final values = await repo.loadAll();
    final pinEnabled = await SecurityService.instance.isPinEnabled();
    final remindersEnabled =
        (values[AppConstants.settingNotifications] ?? '1') == '1';
    NotificationService.instance.enabled = remindersEnabled;
    return AppSettings(
      theme: themePreferenceFromDb(values[AppConstants.settingThemeMode]),
      notificationsEnabled: remindersEnabled,
      profileName: values[AppConstants.settingProfileName] ?? '',
      pinEnabled: pinEnabled,
      biometricEnabled:
          (values[AppConstants.settingBiometric] ?? '0') == '1' && pinEnabled,
      reminderTime:
          values[AppConstants.settingReminderTime] ??
          AppConstants.defaultReminderTime,
      lastBackupAt: DateTime.tryParse(
        values[AppConstants.settingLastBackupAt] ?? '',
      ),
      autoLocalBackupEnabled:
          (values[AppConstants.settingAutoLocalBackup] ?? '0') == '1',
      language: AppLanguage.fromCode(values[AppConstants.settingLanguage]),
      lockTimeoutMinutes:
          int.tryParse(values[AppConstants.settingLockTimeoutMinutes] ?? '') ??
          0,
      activePinProfileName:
          (values[AppConstants.settingActivePinProfile]?.trim().isNotEmpty ==
              true)
          ? values[AppConstants.settingActivePinProfile]
          : null,
    );
  }

  AppSettings? get _current {
    final value = state.value;
    return value;
  }

  Future<void> setTheme(ThemePreference preference) async {
    final current = _current;
    if (current == null) return;
    state = AsyncData(current.copyWith(theme: preference));
    await ref.read(settingsRepositoryProvider).setThemeMode(preference.name);
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    final current = _current;
    if (current == null) return;
    NotificationService.instance.enabled = enabled;
    state = AsyncData(current.copyWith(notificationsEnabled: enabled));
    await ref.read(settingsRepositoryProvider).setNotificationsEnabled(enabled);
    if (enabled) {
      await NotificationService.instance.requestPermission();
      final next = _current;
      if (next != null) {
        await ref
            .read(reminderRepositoryProvider)
            .rescheduleAllPending(notificationTime: next.reminderTime);
      }
    } else {
      await NotificationService.instance.cancelAll();
    }
  }

  Future<void> setReminderTime(String time) async {
    final current = _current;
    if (current == null) return;
    state = AsyncData(current.copyWith(reminderTime: time));
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingReminderTime, time);
    await ref
        .read(reminderRepositoryProvider)
        .rescheduleAllPending(notificationTime: time);
  }

  Future<void> setProfileName(String name) async {
    final current = _current;
    if (current == null) return;
    final trimmed = name.trim();
    state = AsyncData(current.copyWith(profileName: trimmed));
    await ref.read(settingsRepositoryProvider).setProfileName(trimmed);
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    final current = _current;
    if (current == null || !current.pinEnabled) return;
    if (enabled) {
      final authenticated = await SecurityService.instance
          .authenticateBiometric();
      if (!authenticated) return;
    }
    state = AsyncData(current.copyWith(biometricEnabled: enabled));
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingBiometric, enabled ? '1' : '0');
  }

  Future<void> enablePin(String pin) async {
    await SecurityService.instance.setPin(pin);
    final current = _current;
    if (current != null) {
      state = AsyncData(current.copyWith(pinEnabled: true));
    }
    ref.read(appLockProvider.notifier).unlock();
  }

  Future<bool> verifyPin(String pin) async {
    final profile = await SecurityService.instance.verifyPinProfile(pin);
    if (profile != null) {
      await setActivePinProfile(profile.name);
    }
    return profile != null;
  }

  Future<void> setActivePinProfile(String name) async {
    final current = _current;
    if (current == null) return;
    state = AsyncData(current.copyWith(activePinProfileName: name));
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingActivePinProfile, name);
  }

  Future<void> setLockTimeoutMinutes(int minutes) async {
    final current = _current;
    if (current == null) return;
    state = AsyncData(current.copyWith(lockTimeoutMinutes: minutes));
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingLockTimeoutMinutes, '$minutes');
  }

  Future<void> changePin(String newPin) async {
    await SecurityService.instance.setPin(newPin);
    final current = _current;
    if (current != null) {
      state = AsyncData(current.copyWith(pinEnabled: true));
    }
  }

  Future<void> disablePin() async {
    await SecurityService.instance.disablePin();
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingBiometric, '0');
    final current = _current;
    if (current != null) {
      state = AsyncData(
        current.copyWith(pinEnabled: false, biometricEnabled: false),
      );
    }
    ref.read(appLockProvider.notifier).unlock();
  }

  Future<void> setLanguage(AppLanguage language) async {
    final current = _current;
    if (current == null) return;
    state = AsyncData(current.copyWith(language: language));
    await ref.read(settingsRepositoryProvider).setLanguage(language.name);
  }

  Future<void> setAutoLocalBackupEnabled(bool enabled) async {
    final current = _current;
    if (current == null) return;
    state = AsyncData(current.copyWith(autoLocalBackupEnabled: enabled));
    await ref
        .read(settingsRepositoryProvider)
        .setAutoLocalBackupEnabled(enabled);
  }

  Future<void> markBackupCompleted() async {
    final now = DateTime.now();
    final current = _current;
    if (current != null) {
      state = AsyncData(current.copyWith(lastBackupAt: now));
    }
    await ref
        .read(settingsRepositoryProvider)
        .set(AppConstants.settingLastBackupAt, now.toUtc().toIso8601String());
  }

  Future<void> reload() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }
}

/// Whether the user has unlocked the current session. When no PIN is enabled
/// this value is irrelevant and the shell is shown directly.
final appLockProvider = NotifierProvider<AppLockNotifier, bool>(
  AppLockNotifier.new,
);

class AppLockNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void unlock() => state = true;

  void lock() => state = false;
}

// --------------------------------------------------------------------------
// Shell navigation
// --------------------------------------------------------------------------

final selectedTabProvider = NotifierProvider<SelectedTabNotifier, int>(
  SelectedTabNotifier.new,
);

class SelectedTabNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

// --------------------------------------------------------------------------
// Dashboard
// --------------------------------------------------------------------------

final dashboardProvider = FutureProvider<DashboardData>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(dashboardRepositoryProvider).load();
});

// --------------------------------------------------------------------------
// Overdue, aging and credit limits
// --------------------------------------------------------------------------

final overdueSummaryProvider = FutureProvider<OverdueSummary>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(overdueRepositoryProvider).summary();
});

final overdueFilterProvider =
    NotifierProvider<OverdueFilterNotifier, OverdueFilter>(
      OverdueFilterNotifier.new,
    );

class OverdueFilterNotifier extends Notifier<OverdueFilter> {
  @override
  OverdueFilter build() => const OverdueFilter();

  void set(OverdueFilter filter) => state = filter;

  void patch(OverdueFilter Function(OverdueFilter current) update) {
    state = update(state);
  }

  void clearAll() => state = const OverdueFilter();
}

final overdueReportProvider = FutureProvider<OverdueReport>((ref) async {
  ref.watch(dataRevisionProvider);
  final filter = ref.watch(overdueFilterProvider);
  return ref.watch(overdueRepositoryProvider).build(filter: filter);
});

final entityOverdueProvider = FutureProvider.family<EntityOverdueSummary?, int>(
  (ref, entityId) async {
    ref.watch(dataRevisionProvider);
    final summary = await ref
        .watch(overdueRepositoryProvider)
        .summary(entityId: entityId);
    for (final entity in summary.entities) {
      if (entity.entityId == entityId) return entity;
    }
    return null;
  },
);

// --------------------------------------------------------------------------
// Entities
// --------------------------------------------------------------------------

class EntityListArgs {
  const EntityListArgs({
    this.type,
    this.includeArchived = false,
    this.query = '',
    this.groupId,
  });

  final EntityType? type;
  final bool includeArchived;
  final String query;
  final int? groupId;

  @override
  bool operator ==(Object other) {
    return other is EntityListArgs &&
        other.type == type &&
        other.includeArchived == includeArchived &&
        other.query == query &&
        other.groupId == groupId;
  }

  @override
  int get hashCode => Object.hash(type, includeArchived, query, groupId);
}

final entityListProvider =
    FutureProvider.family<List<EntityLedger>, EntityListArgs>((
      ref,
      args,
    ) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(entityRepositoryProvider)
          .getLedgers(
            type: args.type,
            includeArchived: args.includeArchived,
            search: args.query,
            groupId: args.groupId,
          );
    });

final allEntityLedgersProvider = FutureProvider<List<EntityLedger>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(entityRepositoryProvider).getLedgers(includeArchived: true);
});

final activeEntitiesProvider = FutureProvider<List<EntityLedger>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(entityRepositoryProvider).getLedgers(includeArchived: false);
});

final entityGroupsProvider = FutureProvider<List<EntityGroup>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(entityRepositoryProvider).groups();
});

final entityLedgerProvider = FutureProvider.family<EntityLedger?, int>((
  ref,
  id,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(entityRepositoryProvider).getLedger(id);
});

final entityTransactionsProvider =
    FutureProvider.family<List<LedgerTransaction>, int>((ref, entityId) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(transactionRepositoryProvider)
          .forEntity(entityId, sort: TransactionSort.newest);
    });

final entityRemindersProvider =
    FutureProvider.family<List<ReminderWithEntity>, int>((ref, entityId) async {
      ref.watch(dataRevisionProvider);
      return ref.watch(reminderRepositoryProvider).getAll(entityId: entityId);
    });

// --------------------------------------------------------------------------
// Transactions
// --------------------------------------------------------------------------

final categoriesProvider = FutureProvider<List<TransactionCategory>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(organizationRepositoryProvider).categories();
});

final activeCategoriesProvider = FutureProvider<List<TransactionCategory>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref
      .watch(organizationRepositoryProvider)
      .categories(includeArchived: false);
});

final tagsProvider = FutureProvider<List<TransactionTag>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(organizationRepositoryProvider).tags();
});

final activeTagsProvider = FutureProvider<List<TransactionTag>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(organizationRepositoryProvider).tags();
});

final customPaymentModesProvider = FutureProvider<List<CustomPaymentMode>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(paymentModeRepositoryProvider).all();
});

final recurringRulesProvider = FutureProvider<List<RecurringRule>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(recurringRepositoryProvider).all();
});

final recurringOccurrencesProvider =
    FutureProvider.family<List<RecurringOccurrence>, int>((ref, ruleId) async {
      ref.watch(dataRevisionProvider);
      return ref.watch(recurringRepositoryProvider).occurrencesForRule(ruleId);
    });

final templatesProvider =
    FutureProvider.family<List<TransactionTemplate>, String>((
      ref,
      query,
    ) async {
      ref.watch(dataRevisionProvider);
      return ref.watch(templateRepositoryProvider).all(query: query);
    });

final templateProvider = FutureProvider.family<TransactionTemplate?, int>((
  ref,
  id,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(templateRepositoryProvider).getById(id);
});

final transactionFilterProvider =
    NotifierProvider<TransactionFilterNotifier, TransactionFilter>(
      TransactionFilterNotifier.new,
    );

class TransactionFilterNotifier extends Notifier<TransactionFilter> {
  @override
  TransactionFilter build() => const TransactionFilter();

  void set(TransactionFilter filter) => state = filter;

  void patch(TransactionFilter Function(TransactionFilter current) update) {
    state = update(state);
  }

  void clearAll() => state = const TransactionFilter();

  void clearDate() => state = state.clearedDate();
}

final filteredTransactionsProvider = FutureProvider<List<LedgerTransaction>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  final filter = ref.watch(transactionFilterProvider);
  return ref.watch(transactionRepositoryProvider).query(filter);
});

/// Member names that created entries in the open book (virtual books only),
/// for the "Created by" transaction filter.
final transactionCreatorsProvider = FutureProvider<List<String>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(transactionRepositoryProvider).distinctCreators();
});

final transactionProvider = FutureProvider.family<LedgerTransaction?, int>((
  ref,
  id,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(transactionRepositoryProvider).getById(id);
});

final deletedTransactionsProvider = FutureProvider<List<LedgerTransaction>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(transactionRepositoryProvider).listDeleted();
});

final settlementSummaryProvider = FutureProvider.family<SettlementSummary, int>(
  (ref, recoverableSendId) async {
    ref.watch(dataRevisionProvider);
    return ref
        .watch(settlementRepositoryProvider)
        .summaryForRecoverable(recoverableSendId);
  },
);

final receiveSettlementProvider =
    FutureProvider.family<
      ({
        int receivedPaise,
        int allocatedPaise,
        int unallocatedPaise,
        List<ReceivableAllocation> allocations,
      }),
      int
    >((ref, receiveId) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(settlementRepositoryProvider)
          .summaryForReceive(receiveId);
    });

final outstandingRecoverableSendsProvider =
    FutureProvider.family<List<Map<String, Object?>>, int>((
      ref,
      entityId,
    ) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(settlementRepositoryProvider)
          .outstandingRecoverableSends(entityId);
    });

final payableSummaryProvider =
    FutureProvider.family<PayableSettlementSummary, int>((
      ref,
      payableTransactionId,
    ) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(settlementRepositoryProvider)
          .summaryForPayable(payableTransactionId);
    });

final repaymentSendSettlementProvider =
    FutureProvider.family<
      ({
        int sentPaise,
        int allocatedPaise,
        int unallocatedPaise,
        List<PayableAllocation> allocations,
      }),
      int
    >((ref, sendId) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(settlementRepositoryProvider)
          .summaryForRepaymentSend(sendId);
    });

final outstandingRepayableReceivesProvider =
    FutureProvider.family<List<Map<String, Object?>>, int>((
      ref,
      entityId,
    ) async {
      ref.watch(dataRevisionProvider);
      return ref
          .watch(settlementRepositoryProvider)
          .outstandingRepayableReceives(entityId);
    });

final globalSearchProvider = FutureProvider.family<GlobalSearchResults, String>(
  (ref, query) async {
    ref.watch(dataRevisionProvider);
    return ref.watch(globalSearchRepositoryProvider).search(query);
  },
);

// --------------------------------------------------------------------------
// Reports
// --------------------------------------------------------------------------

final reportFilterProvider =
    NotifierProvider<ReportFilterNotifier, ReportFilter>(
      ReportFilterNotifier.new,
    );

class ReportFilterNotifier extends Notifier<ReportFilter> {
  @override
  ReportFilter build() => const ReportFilter();

  void set(ReportFilter filter) => state = filter;

  void patch(ReportFilter Function(ReportFilter current) update) {
    state = update(state);
  }
}

final reportDataProvider = FutureProvider<ReportData>((ref) async {
  ref.watch(dataRevisionProvider);
  final filter = ref.watch(reportFilterProvider);
  return ref.watch(reportRepositoryProvider).build(filter);
});

final savedReportFiltersProvider = FutureProvider<List<SavedReportFilter>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(settingsRepositoryProvider).savedReportFilters();
});

// --------------------------------------------------------------------------
// Reminders
// --------------------------------------------------------------------------

final remindersProvider = FutureProvider<List<ReminderWithEntity>>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(reminderRepositoryProvider).getAll();
});

final pendingReminderCountProvider = FutureProvider<int>((ref) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(reminderRepositoryProvider).pendingCount();
});

// --------------------------------------------------------------------------
// Activity
// --------------------------------------------------------------------------

final activityLogProvider = FutureProvider<List<Map<String, Object?>>>((
  ref,
) async {
  ref.watch(dataRevisionProvider);
  return ref.watch(activityLogRepositoryProvider).recent(limit: 200);
});
