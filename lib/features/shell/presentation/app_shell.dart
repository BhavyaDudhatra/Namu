import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

  static const List<NavigationDestination> _destinations = [
    NavigationDestination(
      icon: Icon(Icons.space_dashboard_outlined),
      selectedIcon: Icon(Icons.space_dashboard_rounded),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.groups_outlined),
      selectedIcon: Icon(Icons.groups_rounded),
      label: 'Entities',
    ),
    NavigationDestination(
      icon: Icon(Icons.swap_horiz_outlined),
      selectedIcon: Icon(Icons.swap_horiz_rounded),
      label: 'Transactions',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights_rounded),
      label: 'Reports',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(selectedTabProvider);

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
            destinations: _destinations,
          ),
        ),
      ),
    );
  }
}
