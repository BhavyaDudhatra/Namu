import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/shortcut_service.dart';
import '../../../core/services/widget_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/models/book.dart';
import '../../../shared/models/enums.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../security/presentation/lock_screen.dart';
import '../../search/presentation/global_search_screen.dart';
import '../../transactions/presentation/transaction_form_screen.dart';
import '../../reports/presentation/overdue_screen.dart';
import 'app_shell.dart';

/// Decides between the splash, the lock screen and the main shell.
class AppGate extends ConsumerStatefulWidget {
  const AppGate({super.key});

  @override
  ConsumerState<AppGate> createState() => _AppGateState();
}

class _AppGateState extends ConsumerState<AppGate> with WidgetsBindingObserver {
  /// How often open virtual books auto-sync while NAMU stays in the
  /// foreground, on top of syncing on start/resume and after every local
  /// transaction/entity change.
  static const Duration _autoSyncInterval = Duration(minutes: 1);

  bool _recurringProcessed = false;
  Timer? _autoSyncTimer;
  ProviderSubscription<AsyncValue<LedgerBook>>? _activeBookWatch;
  int? _liveBookId;
  String? _pendingRoute;
  DateTime? _pausedAt;
  StreamSubscription<String>? _shortcutSub;

  /// Best-effort virtual-book sync on start/resume and periodically while
  /// the app is open (auto-sync). Every joined book is synced, not just the
  /// open one, then the open book is restored. Refreshes the UI only when
  /// something actually changed; failures stay silent (offline-first).
  /// Periodic rounds only bump the data revision — reloading settings would
  /// briefly swap the shell for the splash screen every minute.
  Future<void> _syncSharedBooksQuietly({bool periodic = false}) async {
    try {
      final results = await ref
          .read(sharedBookServiceProvider)
          .syncAllVirtualBooksQuietly();
      final changed = results.values.any((r) => r.pulled > 0 || r.pushed > 0);
      if (changed && mounted) {
        ref.read(dataRevisionProvider.notifier).bump();
        if (!periodic) {
          await ref.read(appSettingsProvider.notifier).reload();
        }
      }
    } catch (_) {
      // Never let sync break startup or resume.
    }
  }

  /// (Re)starts live snapshot sync for the currently open book. When other
  /// phones change records, the service pulls them and calls back here so
  /// the UI refreshes in place — no app restart, page refresh, or manual
  /// Sync now needed.
  Future<void> _restartLiveSync() async {
    _liveBookId = ref.read(activeBookProvider).value?.id;
    try {
      await ref
          .read(sharedBookServiceProvider)
          .startLiveSync(
            onChanged: () {
              if (mounted) ref.read(dataRevisionProvider.notifier).bump();
            },
          );
    } catch (_) {
      // Live sync is best-effort; periodic/triggered sync still covers it.
    }
  }

  Future<void> _processRecurringOnce() async {
    if (_recurringProcessed) return;
    _recurringProcessed = true;
    try {
      final n = await ref.read(recurringRepositoryProvider).processDue();
      if (n > 0) {
        ref.read(dataRevisionProvider.notifier).bump();
      }
    } catch (_) {
      // Local-only best effort; never block app startup.
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shortcutSub = ShortcutService.instance.routes.listen((route) {
      _pendingRoute = route;
      _consumePendingRoute();
    });
    ShortcutService.instance.initialRoute().then((route) {
      if (route != null) {
        _pendingRoute = route;
        _consumePendingRoute();
      }
    });
    unawaited(WidgetService.updateWidgetIfPossible());
    unawaited(_syncSharedBooksQuietly());
    _autoSyncTimer = Timer.periodic(_autoSyncInterval, (_) {
      if (mounted) unawaited(_syncSharedBooksQuietly(periodic: true));
    });
    // Live sync follows the open book: restart listeners whenever the
    // active book changes (switch/create/join in My books).
    _activeBookWatch = ref.listenManual(activeBookProvider, (previous, next) {
      final id = next.value?.id;
      if (id == null || id == _liveBookId) return;
      unawaited(_restartLiveSync());
    });
    unawaited(_restartLiveSync());
  }

  @override
  void dispose() {
    _activeBookWatch?.close();
    ref.read(sharedBookServiceProvider).stopLiveSync();
    _autoSyncTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _shortcutSub?.cancel();
    super.dispose();
  }

  /// Navigates once the app is unlocked and the shell is showing.
  void _consumePendingRoute() {
    final route = _pendingRoute;
    if (route == null) return;
    final settings = ref.read(appSettingsProvider).value;
    if (settings == null) return;
    if (settings.pinEnabled && ref.read(appLockProvider)) return;
    _pendingRoute = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _navigateRoute(route);
    });
  }

  void _navigateRoute(String route) {
    final navigator = Navigator.of(context);
    switch (route) {
      case 'add':
        navigator.push(
          MaterialPageRoute(builder: (_) => const TransactionFormScreen()),
        );
      case 'receive':
        navigator.push(
          MaterialPageRoute(
            builder: (_) => const TransactionFormScreen(
              initialType: TransactionType.receive,
            ),
          ),
        );
      case 'search':
        navigator.push(
          MaterialPageRoute(builder: (_) => const GlobalSearchScreen()),
        );
      case 'overdue':
        navigator.push(
          MaterialPageRoute(builder: (_) => const OverdueScreen()),
        );
      case 'entities':
        ref.read(selectedTabProvider.notifier).select(1);
      case 'home':
        ref.read(selectedTabProvider.notifier).select(0);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final settings = ref.read(appSettingsProvider).value;
    if (state == AppLifecycleState.resumed) {
      unawaited(_restartLiveSync());
      unawaited(_syncSharedBooksQuietly());
      unawaited(WidgetService.updateWidgetIfPossible());
      _consumePendingRoute();
      if (settings?.pinEnabled == true && _pausedAt != null) {
        final timeout = settings!.lockTimeoutMinutes;
        if (timeout > 0 &&
            DateTime.now().difference(_pausedAt!) >=
                Duration(minutes: timeout)) {
          ref.read(appLockProvider.notifier).lock();
        }
        _pausedAt = null;
      }
      return;
    }
    if (settings?.pinEnabled != true) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      final timeout = settings!.lockTimeoutMinutes;
      if (timeout <= 0) {
        ref.read(appLockProvider.notifier).lock();
      } else {
        _pausedAt ??= DateTime.now();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final locked = ref.watch(appLockProvider);

    return settings.when(
      loading: () => const _SplashScreen(),
      error: (error, stack) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              const Spacer(),
              AppErrorView(
                message: 'NAMU could not start.',
                details: error.toString(),
                onRetry: () => ref.read(appSettingsProvider.notifier).reload(),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
      data: (value) {
        if (value.pinEnabled && !locked) {
          return const LockScreen();
        }
        // Process due recurring rules once after the app is unlocked/ready.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _processRecurringOnce();
          _consumePendingRoute();
        });
        return const AppShell();
      },
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 104,
                  height: 104,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: const Color(0xFFE6CA6B).withValues(alpha: 0.55),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.18),
                        blurRadius: 30,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
                    child: Image.asset(
                      'assets/images/app_icon.png',
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  AppConstants.appName,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 32,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 8,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    AppConstants.appTagline,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.88),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 40),
                SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
