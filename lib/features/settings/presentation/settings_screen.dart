import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/services/attachment_service.dart';
import '../../../core/services/excel_export_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/services/security_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/models/app_settings.dart';
import '../../../shared/models/filters.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';
import '../../../shared/widgets/export_sheet.dart';
import '../../books/presentation/books_screen.dart';
import '../../security/presentation/pin_setup_screen.dart';
import '../../transactions/presentation/payment_modes_screen.dart';
import '../../transactions/presentation/recurring_screen.dart';
import '../../transactions/presentation/templates_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _busy = false;
  String _busyLabel = '';

  @override
  Widget build(BuildContext context) {
    final settingsValue = ref.watch(appSettingsProvider);
    final strings = AppStrings.of(settingsValue.value?.language);

    return Scaffold(
      appBar: AppBar(title: Text(strings.settings)),
      body: SafeArea(
        bottom: false,
        child: AsyncView<AppSettings>(
          value: settingsValue,
          onRetry: () => ref.invalidate(appSettingsProvider),
          data: (settings) => RefreshIndicator(
            onRefresh: () => ref.read(appSettingsProvider.notifier).reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              children: [
                if (_busy) ...[
                  _BusyBanner(label: _busyLabel),
                  const SizedBox(height: 12),
                ],
                _ProfileCard(settings: settings),
                const SectionTitle(title: 'Appearance'),
                _ThemeSelector(settings: settings),
                const SizedBox(height: 12),
                _LanguageTile(settings: settings),
                AppCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.payments_outlined),
                    title: const Text('Payment modes'),
                    subtitle: const Text(
                      'Manage custom modes used in transactions',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PaymentModesScreen(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.bookmark_border_rounded),
                    title: const Text('Transaction templates'),
                    subtitle: const Text(
                      'Save reusable entries and repeat them in one tap',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const TemplatesScreen(),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                AppCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.repeat_rounded),
                    title: const Text('Recurring transactions'),
                    subtitle: const Text(
                      'Schedule repeating entries and review due items',
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const RecurringScreen(),
                      ),
                    ),
                  ),
                ),
                const SectionTitle(title: 'Security'),
                _SecurityCard(settings: settings, busy: _busy, run: _run),
                const SectionTitle(
                  title: 'Backup & restore',
                  subtitle: 'Your complete ledger stays on this device',
                ),
                _DataCard(
                  settings: settings,
                  busy: _busy,
                  onExportExcel: _exportExcel,
                  onAutoBackupChanged: (value) => ref
                      .read(appSettingsProvider.notifier)
                      .setAutoLocalBackupEnabled(value),
                  onClearData: _clearData,
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.menu_book_rounded),
                    title: const Text('My books'),
                    subtitle: Text('Separate ledgers on this device'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const BooksScreen()),
                    ),
                  ),
                ),
                const SectionTitle(title: 'About'),
                _AboutCard(settings: settings),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Something went wrong: $error', error: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = '';
        });
      }
    }
  }

  Future<void> _exportExcel() async {
    await _run('Preparing Excel workbook…', () async {
      final ledgers = await ref.read(allEntityLedgersProvider.future);
      final transactions = await ref
          .read(transactionRepositoryProvider)
          .query(const TransactionFilter());
      if (!mounted) return;
      final bytes = ExcelExportService.buildCompleteWorkbook(
        transactions: transactions,
        ledgers: ledgers,
      );
      if (bytes.isEmpty) {
        throw StateError('The Excel workbook came out empty.');
      }
      if (!mounted) return;
      await showExportOptions(
        context,
        bytes: bytes,
        fileName: ExcelExportService.completeFileName(),
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        title: 'Export complete Excel workbook',
        subtitle:
            'All Transactions, People Ledger, Business Ledger, Outstanding '
            'Balances and Financial Summary.',
      );
    });
  }

  Future<void> _clearData() async {
    final first = await showConfirmDialog(
      context,
      title: 'Clear all NAMU data?',
      message:
          'Every entity, transaction, reminder, attachment and activity log '
          'will be deleted from this device. Your PIN and theme settings stay. '
          'Create a backup first if you may need this data.',
      confirmLabel: 'Continue',
      destructive: true,
      icon: Icons.warning_amber_rounded,
    );
    if (!first) return;
    if (!mounted) return;
    final second = await showConfirmDialog(
      context,
      title: 'This cannot be undone',
      message:
          'Type-free double confirmation: permanently erase the entire local '
          'ledger now?',
      confirmLabel: 'Erase everything',
      destructive: true,
      icon: Icons.delete_forever_rounded,
    );
    if (!second) return;
    await _run('Clearing local data…', () async {
      await AttachmentService.instance.deleteAllFiles();
      await NotificationService.instance.cancelAll();
      await ref.read(appDatabaseProvider).clearAllData();
      ref.read(dataRevisionProvider.notifier).bump();
      ref.read(transactionFilterProvider.notifier).clearAll();
      if (!mounted) return;
      showAppSnackBar(context, 'All ledger data has been cleared.');
    });
  }
}

class _BusyBanner extends StatelessWidget {
  const _BusyBanner({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return InfoBanner(
      icon: Icons.hourglass_top_rounded,
      message: label,
      color: Theme.of(context).colorScheme.primary,
      action: const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }
}

class _ProfileCard extends ConsumerWidget {
  const _ProfileCard({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = settings.profileName.trim();
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: AppColors.heroGradient,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              name.isEmpty ? 'N' : name.substring(0, 1).toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'NAMU ledger' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  'Offline · stored only on this device',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.muted(context)),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Edit profile name',
            onPressed: () => _editName(context, ref),
            icon: const Icon(Icons.edit_outlined, size: 20),
          ),
        ],
      ),
    );
  }

  Future<void> _editName(BuildContext context, WidgetRef ref) async {
    final controller = TextEditingController(text: settings.profileName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: 'Display name',
            hintText: 'Shown on the lock screen',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    await ref.read(appSettingsProvider.notifier).setProfileName(result);
  }
}

class _LanguageTile extends ConsumerWidget {
  const _LanguageTile({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppStrings.of(settings.language);
    return AppCard(
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.translate_rounded),
        title: Text(strings.languageLabel),
        subtitle: Text(
          '${settings.language.nativeName} (${settings.language.englishName})',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () async {
          final picked = await showDialog<AppLanguage>(
            context: context,
            builder: (context) => SimpleDialog(
              title: Text(AppStrings.of(settings.language).languageLabel),
              children: [
                for (final language in AppLanguage.values)
                  ListTile(
                    leading: Icon(
                      settings.language == language
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                    ),
                    title: Text(language.nativeName),
                    subtitle: Text(language.englishName),
                    onTap: () => Navigator.pop(context, language),
                  ),
              ],
            ),
          );
          if (picked == null || picked == settings.language) return;
          await ref.read(appSettingsProvider.notifier).setLanguage(picked);
        },
      ),
    );
  }
}

class _ThemeSelector extends ConsumerWidget {
  const _ThemeSelector({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          for (final preference in ThemePreference.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => ref
                      .read(appSettingsProvider.notifier)
                      .setTheme(preference),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: settings.theme == preference
                          ? Theme.of(context).colorScheme.primary
                                .withValues(alpha: 0.10)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: settings.theme == preference
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          preference.icon,
                          size: 21,
                          color: settings.theme == preference
                              ? Theme.of(context).colorScheme.primary
                              : AppColors.muted(context),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          preference.label.split(' ').first,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                fontSize: 10.5,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SecurityCard extends ConsumerWidget {
  const _SecurityCard({
    required this.settings,
    required this.busy,
    required this.run,
  });

  final AppSettings settings;
  final bool busy;
  final Future<void> Function(String label, Future<void> Function() action) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              settings.pinEnabled
                  ? Icons.lock_rounded
                  : Icons.lock_open_rounded,
              color: settings.pinEnabled
                  ? Theme.of(context).colorScheme.primary
                  : AppColors.muted(context),
            ),
            title: Text(settings.pinEnabled ? 'PIN is enabled' : 'App PIN'),
            subtitle: Text(
              settings.pinEnabled
                  ? 'A PIN is required when NAMU opens'
                  : 'Protect the ledger with a 4–6 digit PIN',
            ),
            trailing: settings.pinEnabled
                ? PopupMenuButton<String>(
                    enabled: !busy,
                    tooltip: 'PIN options',
                    onSelected: (value) async {
                      if (value == 'change') {
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                const PinSetupScreen(changeMode: true),
                          ),
                        );
                      } else if (value == 'disable') {
                        final confirmed = await showConfirmDialog(
                          context,
                          title: 'Disable PIN?',
                          message:
                              'NAMU will open without asking for a PIN or '
                              'biometrics. You can enable it again later.',
                          confirmLabel: 'Disable',
                          destructive: true,
                        );
                        if (!confirmed) return;
                        await run(
                          'Disabling PIN…',
                          () => ref
                              .read(appSettingsProvider.notifier)
                              .disablePin(),
                        );
                      }
                    },
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'change', child: Text('Change PIN')),
                      PopupMenuItem(
                        value: 'disable',
                        child: Text('Disable PIN'),
                      ),
                    ],
                  )
                : FilledButton.tonal(
                    onPressed: busy
                        ? null
                        : () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const PinSetupScreen(),
                              ),
                            );
                          },
                    child: const Text('Set up'),
                  ),
          ),
          Divider(height: 1, color: AppColors.lineColor(context)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: settings.biometricEnabled,
            onChanged: settings.pinEnabled && !busy
                ? (value) => run(
                    'Checking biometrics…',
                    () => ref
                        .read(appSettingsProvider.notifier)
                        .setBiometricEnabled(value),
                  )
                : null,
            title: const Text('Biometric unlock'),
            subtitle: Text(
              settings.pinEnabled
                  ? 'Use the device fingerprint / face sensor'
                  : 'Enable a PIN first',
            ),
            secondary: const Icon(Icons.fingerprint_rounded),
          ),
          if (settings.pinEnabled) ...[
            Divider(height: 1, color: AppColors.lineColor(context)),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Lock timeout'),
              subtitle: Text(_timeoutLabel(settings.lockTimeoutMinutes)),
              trailing: const Icon(Icons.chevron_right_rounded),
              enabled: !busy,
              onTap: busy ? null : () => _pickLockTimeout(context, ref),
            ),
            Divider(height: 1, color: AppColors.lineColor(context)),
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Row(
                children: [
                  Text(
                    'PIN profiles',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: busy ? null : () => _addProfile(context, ref),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add profile'),
                  ),
                ],
              ),
            ),
            ..._profileTiles(context, ref),
          ],
        ],
      ),
    );
  }

  String _timeoutLabel(int minutes) => switch (minutes) {
    0 => 'Immediately when app closes',
    1 => 'After 1 minute in background',
    _ => 'After $minutes minutes in background',
  };

  String _profileSubtitle(PinProfile profile) {
    final active =
        settings.activePinProfileName != null &&
        profile.name == settings.activePinProfileName;
    return active
        ? 'Active now'
        : 'Tap to switch is not needed — any PIN unlocks';
  }

  List<Widget> _profileTiles(BuildContext context, WidgetRef ref) {
    final profiles =
        ref.watch(pinProfilesProvider).value ?? const <PinProfile>[];
    return [
      for (final profile in profiles)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline_rounded),
          title: Text(profile.displayName),
          subtitle: Text(_profileSubtitle(profile)),
          trailing: PopupMenuButton<String>(
            enabled: !busy,
            tooltip: 'Profile options',
            onSelected: (value) {
              if (value == 'rename') {
                _renameProfile(context, ref, profile);
              } else if (value == 'delete') {
                _deleteProfile(context, ref, profile);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: Text('Rename')),
              PopupMenuItem(value: 'delete', child: Text('Delete profile')),
            ],
          ),
        ),
    ];
  }

  Future<void> _pickLockTimeout(BuildContext context, WidgetRef ref) async {
    const options = [0, 1, 5, 15, 30];
    final picked = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Lock timeout'),
        children: [
          for (final minutes in options)
            ListTile(
              leading: Icon(
                settings.lockTimeoutMinutes == minutes
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
              ),
              title: Text(_timeoutLabel(minutes)),
              onTap: () => Navigator.pop(context, minutes),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await ref.read(appSettingsProvider.notifier).setLockTimeoutMinutes(picked);
  }

  Future<String?> _askText(
    BuildContext context, {
    required String title,
    required String label,
    String initial = '',
    bool obscure = false,
    bool numeric = false,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          obscureText: obscure,
          keyboardType: numeric ? TextInputType.number : TextInputType.text,
          maxLength: numeric ? 6 : 40,
          decoration: InputDecoration(labelText: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _addProfile(BuildContext context, WidgetRef ref) async {
    if (!context.mounted) return;
    final name = await _askText(
      context,
      title: 'New PIN profile',
      label: 'Profile name',
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final pin = await _askText(
      context,
      title: 'Set PIN for $name',
      label: '4–6 digit PIN',
      obscure: true,
      numeric: true,
    );
    if (pin == null || pin.length < 4 || !context.mounted) {
      if (context.mounted) {
        showAppSnackBar(context, 'PIN must be 4–6 digits.', error: true);
      }
      return;
    }
    await run('Adding PIN profile…', () async {
      await SecurityService.instance.addProfile(name, pin);
      ref.read(dataRevisionProvider.notifier).bump();
    });
  }

  Future<void> _renameProfile(
    BuildContext context,
    WidgetRef ref,
    PinProfile profile,
  ) async {
    final name = await _askText(
      context,
      title: 'Rename profile',
      label: 'Profile name',
      initial: profile.name,
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    await run('Renaming profile…', () async {
      await SecurityService.instance.renameProfile(profile.id, name);
      ref.read(dataRevisionProvider.notifier).bump();
      await ref.read(appSettingsProvider.notifier).reload();
    });
  }

  Future<void> _deleteProfile(
    BuildContext context,
    WidgetRef ref,
    PinProfile profile,
  ) async {
    final profiles =
        ref.read(pinProfilesProvider).value ?? const <PinProfile>[];
    final isLast = profiles.length <= 1;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete profile "${profile.displayName}"?',
      message: isLast
          ? 'This is the only PIN profile. Deleting it turns the app PIN off.'
          : 'This PIN will no longer unlock NAMU. Other profiles keep working.',
      confirmLabel: 'Delete profile',
      destructive: true,
      icon: Icons.delete_outline_rounded,
    );
    if (!confirmed || !context.mounted) return;
    await run('Deleting profile…', () async {
      await SecurityService.instance.removeProfile(profile.id);
      ref.read(dataRevisionProvider.notifier).bump();
      await ref.read(appSettingsProvider.notifier).reload();
    });
  }
}

class _DataCard extends StatelessWidget {
  const _DataCard({
    required this.settings,
    required this.busy,
    required this.onExportExcel,
    required this.onAutoBackupChanged,
    required this.onClearData,
  });

  final AppSettings settings;
  final bool busy;
  final Future<void> Function() onExportExcel;
  final ValueChanged<bool> onAutoBackupChanged;
  final Future<void> Function() onClearData;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.schedule_rounded),
            title: const Text('Automatic local backup'),
            subtitle: const Text(
              'Saves a copy on this device about once a week at startup',
            ),
            value: settings.autoLocalBackupEnabled,
            onChanged: busy ? null : onAutoBackupChanged,
          ),
          Divider(height: 1, color: AppColors.lineColor(context)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.grid_on_rounded),
            title: const Text('Export complete Excel workbook'),
            subtitle: const Text(
              'Transactions, ledgers, outstanding and summary sheets',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            enabled: !busy,
            onTap: busy ? null : onExportExcel,
          ),
          Divider(height: 1, color: AppColors.lineColor(context)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.delete_forever_rounded,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              'Clear all data',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            subtitle: const Text('Irreversible — back up first'),
            enabled: !busy,
            onTap: busy ? null : onClearData,
          ),
        ],
      ),
    );
  }
}

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: AppColors.heroGradient,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: const Text(
                  'N',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppConstants.appName,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                      ),
                    ),
                    Text(
                      'Version ${AppConstants.appVersion} '
                      '(build ${AppConstants.appBuild})',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            AppConstants.appTagline,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.muted(context)),
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Text(
            'Privacy',
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'NAMU never connects to the internet, has no accounts or cloud '
            'sync, and does not collect analytics. Your ledger, attachments '
            'and reminders live in this device\'s private app storage. '
            'Currency: INR (₹). Dates: DD-MM-YYYY.',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: AppColors.muted(context), height: 1.5),
          ),
        ],
      ),
    );
  }
}
