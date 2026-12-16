import 'package:flutter/material.dart';

import '../../core/services/calculator_service.dart';
import '../../core/theme/app_colors.dart';

/// Shows the calculator sheet and returns the chosen amount in minor units
/// (paise/cents/yen), or null when cancelled.
Future<int?> showCalculatorSheet(
  BuildContext context, {
  required int Function(double major) toMinor,
  required String Function(int minor) formatMinor,
}) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CalculatorSheet(toMinor: toMinor, formatMinor: formatMinor),
  );
}

/// In-form calculator with a live preview. The result is converted to minor
/// units by the caller-provided [toMinor] so stored amounts stay integers.
class CalculatorSheet extends StatefulWidget {
  const CalculatorSheet({
    super.key,
    required this.toMinor,
    required this.formatMinor,
  });

  final int Function(double major) toMinor;
  final String Function(int minor) formatMinor;

  @override
  State<CalculatorSheet> createState() => _CalculatorSheetState();
}

class _CalculatorSheetState extends State<CalculatorSheet> {
  String _expression = '';

  int? get _resultMinor {
    if (_expression.isEmpty) return null;
    try {
      final major = CalculatorService.evaluate(_expression);
      final minor = widget.toMinor(major);
      return minor > 0 ? minor : null;
    } catch (_) {
      return null;
    }
  }

  void _press(String key) {
    setState(() {
      switch (key) {
        case 'C':
          _expression = '';
        case '\u232b':
          if (_expression.isNotEmpty) {
            _expression = _expression.substring(0, _expression.length - 1);
          }
        case '.':
          if (!_currentNumberHasDot) _expression += key;
        case '=':
          final result = _resultMinor;
          if (result != null) {
            _expression = widget.formatMinor(result);
          }
        default:
          _expression += key;
      }
    });
  }

  bool get _currentNumberHasDot {
    final tail = _expression.split(RegExp(r'[+\-\u00d7\u00f7()%]')).last;
    return tail.contains('.');
  }

  @override
  Widget build(BuildContext context) {
    final result = _resultMinor;
    const keys = [
      'C',
      '(',
      ')',
      '\u00f7',
      '7',
      '8',
      '9',
      '\u00d7',
      '4',
      '5',
      '6',
      '\u2212',
      '1',
      '2',
      '3',
      '+',
      '0',
      '.',
      '\u232b',
      '%',
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Calculator',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: AppColors.card(context),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.lineColor(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _expression.isEmpty ? '0' : _expression,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      result == null
                          ? '\u2014'
                          : '= ${widget.formatMinor(result)}',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: AppColors.muted(context)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                childAspectRatio: 1.5,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                children: [
                  for (final key in keys)
                    OutlinedButton(
                      onPressed: () => _press(key),
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        key,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _press('='),
                      child: const Text('='),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: result == null
                          ? null
                          : () => Navigator.pop(context, result),
                      child: const Text('Use amount'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
