import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/shell/presentation/app_gate.dart';
import 'shared/models/app_settings.dart';
import 'shared/providers/app_providers.dart';

class NamuApp extends ConsumerWidget {
  const NamuApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final preference = settings.value?.theme ?? ThemePreference.system;

    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: preference.themeMode,
      home: const AppGate(),
    );
  }
}
