import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/security_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/providers/app_providers.dart';

/// Full-screen PIN / biometric lock. Shown whenever the app is opened with a
/// PIN enabled, and again after the app has been in the background.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  static const int _maxDigits = 6;
  static const int _minDigits = 4;

  final StringBuffer _pin = StringBuffer();
  bool _checking = false;
  bool _error = false;
  bool _biometricAvailable = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometrics());
  }

  Future<void> _tryBiometrics() async {
    final settings = ref.read(appSettingsProvider).value;
    if (settings == null || !settings.biometricEnabled) return;
    final available = await SecurityService.instance.canUseBiometrics();
    if (!mounted) return;
    setState(() => _biometricAvailable = available);
    if (!available) return;
    final authenticated =
        await SecurityService.instance.authenticateBiometric();
    if (!mounted) return;
    if (authenticated) {
      ref.read(appLockProvider.notifier).unlock();
    }
  }

  void _append(String digit) {
    if (_checking) return;
    if (_pin.length >= _maxDigits) return;
    setState(() {
      _pin.write(digit);
      _error = false;
    });
    HapticFeedback.selectionClick();
  }

  void _backspace() {
    if (_checking || _pin.isEmpty) return;
    setState(() {
      final text = _pin.toString();
      _pin
        ..clear()
        ..write(text.substring(0, text.length - 1));
      _error = false;
    });
  }

  Future<void> _submit() async {
    if (_checking || _pin.length < _minDigits) return;
    setState(() {
      _checking = true;
      _error = false;
    });
    final ok = await ref
        .read(appSettingsProvider.notifier)
        .verifyPin(_pin.toString());
    if (!mounted) return;
    if (ok) {
      ref.read(appLockProvider.notifier).unlock();
    } else {
      HapticFeedback.heavyImpact();
      setState(() {
        _checking = false;
        _error = true;
        _pin.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider).value;
    final name = settings?.profileName.trim() ?? '';

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: AppColors.heroGradient),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 24,
                    ),
                    child: Column(
                      children: [
                        const Spacer(flex: 2),
                        Container(
                          width: 78,
                          height: 78,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.22),
                            ),
                          ),
                          child: const Icon(
                            Icons.lock_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          name.isEmpty ? 'Welcome back' : 'Welcome back,',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 15,
                          ),
                        ),
                        if (name.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          'Enter your ${AppConstants.appName} PIN to unlock',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.7),
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 26),
                        _Dots(
                          length: _pin.length,
                          max: _maxDigits,
                          error: _error,
                        ),
                        AnimatedSize(
                          duration: const Duration(milliseconds: 180),
                          child: _error
                              ? Padding(
                                  padding: const EdgeInsets.only(top: 14),
                                  child: Text(
                                    'That PIN did not match. Try again.',
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                        const SizedBox(height: 18),
                        _Keypad(
                          enabled: !_checking,
                          onDigit: _append,
                          onBackspace: _backspace,
                        ),
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_biometricAvailable) ...[
                              _CircleAction(
                                icon: Icons.fingerprint_rounded,
                                label: 'Biometrics',
                                onTap: _tryBiometrics,
                              ),
                              const SizedBox(width: 14),
                            ],
                            _UnlockButton(
                              enabled:
                                  _pin.length >= _minDigits &&
                                  !_checking,
                              checking: _checking,
                              onPressed: _submit,
                            ),
                          ],
                        ),
                        const Spacer(flex: 3),
                        Text(
                          'Your ledger is stored only on this device.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.5),
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({
    required this.length,
    required this.max,
    required this.error,
  });

  final int length;
  final int max;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var index = 0; index < max; index++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            margin: const EdgeInsets.symmetric(horizontal: 5),
            width: index < length ? 16 : 12,
            height: index < length ? 16 : 12,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: error
                  ? Colors.white.withValues(alpha: 0.45)
                  : index < length
                  ? Colors.white
                  : Colors.white.withValues(alpha: 0.22),
              border: Border.all(
                color: Colors.white.withValues(alpha: error ? 0.9 : 0.5),
                width: error ? 2 : 1.2,
              ),
            ),
          ),
      ],
    );
  }
}

class _Keypad extends StatelessWidget {
  const _Keypad({
    required this.enabled,
    required this.onDigit,
    required this.onBackspace,
  });

  final bool enabled;
  final ValueChanged<String> onDigit;
  final VoidCallback onBackspace;

  @override
  Widget build(BuildContext context) {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['', '0', 'back'],
    ];
    return Column(
      children: [
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final key in row)
                  SizedBox(
                    width: 78,
                    height: 62,
                    child: key.isEmpty
                        ? const SizedBox.shrink()
                        : key == 'back'
                        ? _Key(
                            enabled: enabled,
                            onTap: onBackspace,
                            child: const Icon(
                              Icons.backspace_outlined,
                              color: Colors.white,
                              size: 22,
                            ),
                          )
                        : _Key(
                            enabled: enabled,
                            onTap: () => onDigit(key),
                            child: Text(
                              key,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 26,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.child,
    required this.onTap,
    required this.enabled,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7),
      child: Material(
        color: Colors.white.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(18),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _CircleAction extends StatelessWidget {
  const _CircleAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Material(
        color: Colors.white.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 54,
            height: 54,
            child: Icon(icon, color: Colors.white, size: 26),
          ),
        ),
      ),
    );
  }
}

class _UnlockButton extends StatelessWidget {
  const _UnlockButton({
    required this.enabled,
    required this.checking,
    required this.onPressed,
  });

  final bool enabled;
  final bool checking;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: FilledButton.icon(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.emeraldDeep,
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.2),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
          padding: const EdgeInsets.symmetric(horizontal: 26),
        ),
        icon: checking
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.lock_open_rounded, size: 19),
        label: const Text('Unlock'),
      ),
    );
  }
}
