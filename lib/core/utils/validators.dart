import 'package:flutter/services.dart';

/// Shared form validation messages so every screen behaves consistently.
class Validators {
  Validators._();

  static String? name(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Name is required';
    }
    if (value.trim().length > 120) {
      return 'Name is too long';
    }
    return null;
  }

  static String? phone(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 7 || digits.length > 15) {
      return 'Enter a valid phone number';
    }
    if (!RegExp(r'^\+?[0-9][0-9\s\-()]*$').hasMatch(text)) {
      return 'Phone number contains invalid characters';
    }
    return null;
  }

  static String? email(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return null;
    final regex = RegExp(
      r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$",
    );
    if (!regex.hasMatch(text)) return 'Enter a valid email address';
    return null;
  }

  static String? amount(String? value, {bool required = true}) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return required ? 'Amount is required' : null;
    final parsed = RegExp(r'^\d{1,12}(?:\.\d{0,2})?$').hasMatch(text);
    if (!parsed) return 'Enter a valid amount (up to 2 decimals)';
    if (double.tryParse(text) == 0) return 'Amount must be greater than zero';
    return null;
  }

  static String? pin(String? value) {
    final text = (value ?? '').trim();
    if (text.length < 4 || text.length > 6) {
      return 'PIN must be 4 to 6 digits';
    }
    if (!RegExp(r'^\d+$').hasMatch(text)) return 'PIN must contain digits only';
    return null;
  }

  static String? requiredText(String? value, String label) {
    if (value == null || value.trim().isEmpty) return '$label is required';
    return null;
  }
}

/// Restricts amount input to digits and at most two decimal places, while
/// preventing the user from exceeding [maxLength] rupee digits.
class AmountInputFormatter extends TextInputFormatter {
  AmountInputFormatter({this.maxLength = 12, this.decimalDigits = 2});

  final int maxLength;
  final int decimalDigits;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    if (!RegExp(r'^\d*\.?\d{0,' + decimalDigits.toString() + r'}$')
        .hasMatch(text)) {
      return oldValue;
    }
    final parts = text.split('.');
    if (parts.first.length > maxLength) return oldValue;
    return newValue;
  }
}

/// Uppercase-free, whitespace-trimming formatter used for names.
class NoLeadingSpaceFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.startsWith(' ')) return oldValue;
    return newValue;
  }
}

/// Digits-only formatter (used for OTP-style PIN entry).
class PinInputFormatter extends TextInputFormatter {
  PinInputFormatter({this.maxLength = 6});

  final int maxLength;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > maxLength) return oldValue;
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}
