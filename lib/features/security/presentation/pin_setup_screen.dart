import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/providers/app_providers.dart';
import '../../../shared/widgets/common.dart';

/// Creates a new PIN or changes the existing one.
///
/// The PIN itself is never stored: only a salted hash in the platform secure
/// storage. It is deliberately never included in database backups.
class PinSetupScreen extends ConsumerStatefulWidget {
  const PinSetupScreen({super.key, this.changeMode = false});

  final bool changeMode;

  @override
  ConsumerState<PinSetupScreen> createState() => _PinSetupScreenState();
}

class _PinSetupScreenState extends ConsumerState<PinSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  bool _obscure = true;

  @override
  void dispose() {
    _current.dispose();
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final notifier = ref.read(appSettingsProvider.notifier);
      if (widget.changeMode) {
        final ok = await notifier.verifyPin(_current.text);
        if (!ok) {
          if (mounted) {
            setState(() => _saving = false);
            showAppSnackBar(
              context,
              'The current PIN is incorrect.',
              error: true,
            );
          }
          return;
        }
      }
      if (widget.changeMode) {
        await notifier.changePin(_pin.text);
      } else {
        await notifier.enablePin(_pin.text);
      }
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      showAppSnackBar(
        context,
        widget.changeMode ? 'PIN changed.' : 'PIN enabled. Keep it safe.',
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        showAppSnackBar(context, 'Could not save PIN: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.changeMode ? 'Change PIN' : 'Set up PIN'),
      ),
      body: SafeArea(
        bottom: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Center(
                child: Container(
                  width: 74,
                  height: 74,
                  decoration: BoxDecoration(
                    gradient: AppColors.heroGradient,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Icon(
                    Icons.pin_rounded,
                    color: Colors.white,
                    size: 34,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                widget.changeMode
                    ? 'Choose a new PIN'
                    : 'Protect your ledger with a PIN',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Use ${AppConstants.minPinLength}–${AppConstants.maxPinLength} digits. '
                'The PIN is stored only on this device and is never uploaded '
                'or included in backups.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.muted(context),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 24),
              if (widget.changeMode) ...[
                TextFormField(
                  controller: _current,
                  keyboardType: TextInputType.number,
                  obscureText: _obscure,
                  maxLength: AppConstants.maxPinLength,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Current PIN',
                    prefixIcon: const Icon(Icons.lock_outline_rounded),
                    counterText: '',
                    suffixIcon: _VisibilityToggle(
                      obscured: _obscure,
                      onTap: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  validator: (value) => _validate(value, required: true),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _pin,
                keyboardType: TextInputType.number,
                obscureText: _obscure,
                maxLength: AppConstants.maxPinLength,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: widget.changeMode ? 'New PIN' : 'PIN',
                  prefixIcon: const Icon(Icons.pin_outlined),
                  counterText: '',
                  helperText:
                      '${AppConstants.minPinLength}–${AppConstants.maxPinLength} digits',
                ),
                validator: (value) => _validate(value),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _confirm,
                keyboardType: TextInputType.number,
                obscureText: _obscure,
                maxLength: AppConstants.maxPinLength,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Confirm PIN',
                  prefixIcon: Icon(Icons.check_circle_outline_rounded),
                  counterText: '',
                ),
                validator: (value) {
                  if (value != _pin.text) return 'PINs do not match';
                  return _validate(value);
                },
              ),
              const SizedBox(height: 22),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.lock_rounded),
                label: Text(widget.changeMode ? 'Update PIN' : 'Enable PIN'),
              ),
              const SizedBox(height: 12),
              InfoBanner(
                icon: Icons.info_outline_rounded,
                message:
                    'If you forget the PIN you can still restore a NAMU '
                    'backup. The PIN is never part of the backup, so plan to '
                    'keep your data safe.',
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _validate(String? value, {bool required = true}) {
    final text = value ?? '';
    if (text.isEmpty) return required ? 'Enter a PIN' : null;
    if (text.length < AppConstants.minPinLength) {
      return 'Use at least ${AppConstants.minPinLength} digits';
    }
    if (text.length > AppConstants.maxPinLength) {
      return 'Use at most ${AppConstants.maxPinLength} digits';
    }
    if (!RegExp(r'^\d+$').hasMatch(text)) return 'PIN must be numeric';
    return null;
  }
}

class _VisibilityToggle extends StatelessWidget {
  const _VisibilityToggle({required this.obscured, required this.onTap});

  final bool obscured;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: obscured ? 'Show PIN' : 'Hide PIN',
      onPressed: onTap,
      icon: Icon(
        obscured ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        size: 20,
      ),
    );
  }
}
