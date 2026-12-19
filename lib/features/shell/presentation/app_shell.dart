import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/providers/app_providers.dart';
import '../../dashboard/presentation/dashboard_screen.dart';
import '../../entities/presentation/entity_list_screen.dart';
import '../../reports/presentation/reports_screen.dart';
import '../../transactions/presentation/transaction_list_screen.dart';

/// Main navigation shell: Home, Entities, Transactions, Reports.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  static const List<Widget> _pages = [
    DashboardScreen(),
    EntityListScreen(),
    TransactionListScreen(),
    ReportsScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(selectedTabProvider);
    final strings = AppStrings.of(
      ref.watch(appSettingsProvider).value?.language,
    );
    final destinations = [
      NavigationDestination(
        icon: const Icon(Icons.space_dashboard_outlined),
        selectedIcon: const Icon(Icons.space_dashboard_rounded),
        label: strings.home,
      ),
      NavigationDestination(
        icon: const Icon(Icons.groups_outlined),
        selectedIcon: const Icon(Icons.groups_rounded),
        label: strings.entities,
      ),
      NavigationDestination(
        icon: const Icon(Icons.swap_horiz_outlined),
        selectedIcon: const Icon(Icons.swap_horiz_rounded),
        label: strings.transactions,
      ),
      NavigationDestination(
        icon: const Icon(Icons.insights_outlined),
        selectedIcon: const Icon(Icons.insights_rounded),
        label: strings.reports,
      ),
    ];

    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          ref.read(selectedTabProvider.notifier).select(0);
        }
      },
      child: Scaffold(
        body: IndexedStack(index: index, children: _pages),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: AppColors.lineColor(context)),
            ),
          ),
          child: NavigationBar(
            selectedIndex: index,
            onDestinationSelected: (value) =>
                ref.read(selectedTabProvider.notifier).select(value),
            destinations: destinations,
          ),
        ),
      ),
    );
  }
}
