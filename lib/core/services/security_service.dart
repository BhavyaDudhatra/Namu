import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../constants/app_constants.dart';

/// PIN + biometric security.
///
/// The PIN itself is never stored. A random salt and a stretched hash are kept
/// in the platform secure storage (Android Keystore backed), separate from the
/// SQLite database. This means restoring a database backup can never silently
/// re-enable an unknown PIN.
class SecurityService {
  SecurityService._();

  static final SecurityService instance = SecurityService._();

  static const int _iterations = 20000;

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );
  final LocalAuthentication _localAuth = LocalAuthentication();

  bool? _pinEnabledCache;

  Future<void> initialize() async {
    await isPinEnabled();
  }

  Future<bool> isPinEnabled() async {
    try {
      final enabled = await _storage.read(key: AppConstants.pinEnabledKey);
      final hash = await _storage.read(key: AppConstants.pinHashKey);
      final result = enabled == '1' && hash != null;
      _pinEnabledCache = result;
      return result;
    } catch (error) {
      debugPrint('Secure storage unavailable: $error');
      return _pinEnabledCache ?? false;
    }
  }

  bool get cachedPinEnabled => _pinEnabledCache ?? false;

  Future<void> setPin(String pin) async {
    final salt = _randomBytes(16);
    final hash = _derive(pin, salt);
    await _storage.write(
      key: AppConstants.pinSaltKey,
      value: base64Encode(salt),
    );
    await _storage.write(
      key: AppConstants.pinHashKey,
      value: base64Encode(hash),
    );
    await _storage.write(key: AppConstants.pinEnabledKey, value: '1');
    _pinEnabledCache = true;
  }

  Future<bool> verifyPin(String pin) async {
    try {
      final saltText = await _storage.read(key: AppConstants.pinSaltKey);
      final hashText = await _storage.read(key: AppConstants.pinHashKey);
      if (saltText == null || hashText == null) return false;
      final salt = base64Decode(saltText);
      final expected = base64Decode(hashText);
      final actual = _derive(pin, salt);
      return _constantTimeEquals(expected, actual);
    } catch (error) {
      debugPrint('PIN verification failed: $error');
      return false;
    }
  }

  Future<void> disablePin() async {
    await _storage.delete(key: AppConstants.pinHashKey);
    await _storage.delete(key: AppConstants.pinSaltKey);
    await _storage.write(key: AppConstants.pinEnabledKey, value: '0');
    _pinEnabledCache = false;
  }

  Future<bool> canUseBiometrics() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      if (!supported) return false;
      final canCheck = await _localAuth.canCheckBiometrics;
      return canCheck;
    } catch (error) {
      debugPrint('Biometric capability check failed: $error');
      return false;
    }
  }

  Future<List<BiometricType>> availableBiometrics() async {
    try {
      return await _localAuth.getAvailableBiometrics();
    } catch (error) {
      debugPrint('Biometric list unavailable: $error');
      return const [];
    }
  }

  Future<bool> authenticateBiometric() async {
    try {
      return await _localAuth.authenticate(
        localizedReason: 'Unlock NAMU',
        persistAcrossBackgrounding: true,
      );
    } catch (error) {
      debugPrint('Biometric authentication failed: $error');
      return false;
    }
  }

  List<int> _randomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }

  List<int> _derive(String pin, List<int> salt) {
    var value = <int>[...utf8.encode(pin), ...salt];
    for (var i = 0; i < _iterations; i++) {
      value = sha256.convert([...value, ...salt]).bytes;
    }
    return value;
  }

  bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var result = 0;
    for (var i = 0; i < a.length; i++) {
      result |= a[i] ^ b[i];
    }
    return result == 0;
  }
}
