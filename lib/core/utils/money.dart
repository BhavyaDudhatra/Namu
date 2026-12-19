import 'package:intl/intl.dart';

import '../constants/app_constants.dart';

/// Central money handling.
///
/// All monetary values are stored and calculated as integer **paise**
/// (1 rupee = 100 paise). Floating point is only used for presentation.
class Money {
  Money._();

  static final NumberFormat _inr = NumberFormat.currency(
    locale: AppConstants.locale,
    symbol: AppConstants.currencySymbol,
    decimalDigits: 2,
  );

  static final NumberFormat _plain = NumberFormat.decimalPatternDigits(
    locale: AppConstants.locale,
    decimalDigits: 2,
  );

  static final NumberFormat _plainInteger = NumberFormat.decimalPattern(
    AppConstants.locale,
  );

  /// Formats paise as `₹1,00,000.00`.
  ///
  /// [showSign] prefixes positive values with `+` and negative values with `-`.
  /// By default negative values are shown with a leading minus sign.
  static String format(int paise, {bool showSign = false}) {
    final negative = paise < 0;
    final absolute = paise.abs();
    final value = absolute / 100;
    final text = _inr.format(value);
    if (negative) return '-$text';
    if (showSign && absolute > 0) return '+$text';
    return text;
  }

  static const Map<String, String> currencySymbols = {
    'INR': '\u20B9',
    'USD': '\$',
    'EUR': '\u20AC',
    'GBP': '\u00A3',
    'AED': 'AED ',
    'JPY': '\u00A5',
    'AUD': 'A\$',
    'CAD': 'C\$',
    'SGD': 'S\$',
  };

  /// Formats a minor-unit amount in its own currency (e.g. USD cents).
  static String formatForCurrency(int minorAmount, String code) {
    final exponent = _exponents[code.toUpperCase()] ?? 2;
    final factor = exponent == 0
        ? 1
        : exponent == 2
        ? 100
        : 1000;
    final value = minorAmount / factor;
    final symbol = currencySymbols[code.toUpperCase()] ?? '$code ';
    final formatted = exponent == 0
        ? _plainInteger.format(minorAmount.abs())
        : _plain.format(value.abs());
    return '${minorAmount < 0 ? '-' : ''}$symbol$formatted';
  }

  static const Map<String, int> _exponents = {
    'INR': 2,
    'USD': 2,
    'EUR': 2,
    'GBP': 2,
    'AED': 2,
    'JPY': 0,
    'AUD': 2,
    'CAD': 2,
    'SGD': 2,
  };

  /// Formats paise without the currency symbol, e.g. `1,00,000.00`.
  static String formatPlain(int paise) => _plain.format(paise.abs() / 100);

  /// Formats a whole number using Indian digit grouping.
  static String count(int value) => _plainInteger.format(value);

  /// Formats paise for an editable amount field (`1234.50`).
  static String toInput(int paise) {
    final rupees = paise ~/ 100;
    final fraction = paise % 100;
    if (fraction == 0) return rupees.toString();
    return '$rupees.${fraction.toString().padLeft(2, '0')}';
  }

  /// Converts an amount string in rupees into integer paise.
  ///
  /// Returns `null` when the input is not a valid amount with up to two
  /// decimal places, is zero, or exceeds [AppConstants.maxAmountPaise].
  static int? parseToPaise(String raw, {bool allowZero = false}) {
    var value = raw.trim().replaceAll(',', '').replaceAll('\u20B9', '');
    value = value.replaceAll(' ', '');
    if (value.isEmpty) return null;

    final match = RegExp(r'^(\d{1,12})(?:\.(\d{0,2}))?$').firstMatch(value);
    if (match == null) return null;

    final rupees = int.tryParse(match.group(1)!);
    if (rupees == null) return null;
    final fractionText = match.group(2) ?? '';
    final paiseFraction = fractionText.isEmpty
        ? 0
        : int.parse(fractionText.padRight(2, '0'));

    final total = rupees * 100 + paiseFraction;
    if (total > AppConstants.maxAmountPaise) return null;
    if (!allowZero && total == 0) return null;
    return total;
  }

  /// A compact display used inside chart labels (e.g. `1.2L`, `45k`).
  static String compact(int paise) {
    final rupees = paise / 100;
    final absolute = rupees.abs();
    final sign = rupees < 0 ? '-' : '';
    if (absolute >= 10000000) {
      return '$sign${_trim(absolute / 10000000)}Cr';
    }
    if (absolute >= 100000) {
      return '$sign${_trim(absolute / 100000)}L';
    }
    if (absolute >= 1000) {
      return '$sign${_trim(absolute / 1000)}k';
    }
    return '$sign${absolute.round()}';
  }

  static String _trim(double value) {
    if (value >= 100) return value.round().toString();
    return value.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }
}
