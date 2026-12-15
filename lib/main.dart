import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/database/app_database.dart';
import 'core/services/notification_service.dart';
import 'core/services/security_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Everything runs locally: open the on-device database and initialize the
  // local notification + secure-storage services before the first frame so the
  // UI never shows a half-ready ledger.
  await AppDatabase.instance.initialize();
  await NotificationService.instance.initialize();
  await SecurityService.instance.initialize();

  runApp(const ProviderScope(child: NamuApp()));
}
