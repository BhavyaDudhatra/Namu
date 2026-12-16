import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../constants/app_constants.dart';

/// Public view of one PIN profile (no secret material).
class PinProfile {
  const PinProfile({
    required this.id,
    required this.name,
    required this.createdAt,
  });

  final String id;
  final String name;
  final DateTime createdAt;

  String get displayName => name.trim().isEmpty ? 'Default' : name.trim();
}

class _ProfileRecord {
  const _ProfileRecord({
    required this.id,
    required this.name,
    required this.salt,
    required this.hash,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String salt;
  final String hash;
  final DateTime createdAt;

  PinProfile toPublic() => PinProfile(id: id, name: name, createdAt: createdAt);

  _ProfileRecord copyWith({String? name, String? salt, String? hash}) {
    return _ProfileRecord(
      id: id,
      name: name ?? this.name,
      salt: salt ?? this.salt,
      hash: hash ?? this.hash,
      createdAt: createdAt,
    );
  }
}

/// PIN + biometric security, with support for multiple named PIN profiles.
///
/// The PIN itself is never stored. Random salts and stretched hashes are kept
/// in the platform secure storage (Android Keystore backed), separate from the
/// SQLite database. This means restoring a database backup can never silently
/// re-enable an unknown PIN. A legacy single PIN migrates into a "Default"
/// profile on first use, and the legacy keys mirror the first profile so older
/// readers keep working.
class SecurityService {
  SecurityService._();

  static final SecurityService instance = SecurityService._();

  static const int _iterations = 20000;

  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );
  final LocalAuthentication _localAuth = LocalAuthentication();

  bool? _pinEnabledCache;
  String? _activeProfileId;

  Future<void> initialize() async {
    await profiles();
  }

  Future<List<_ProfileRecord>> _readRecords() async {
    final raw = await _storage.read(key: AppConstants.pinProfilesKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['profiles'] is List) {
          final records = <_ProfileRecord>[];
          for (final item in decoded['profiles'] as List) {
            if (item is! Map) continue;
            records.add(
              _ProfileRecord(
                id: item['id'] as String? ?? '',
                name: item['name'] as String? ?? 'Default',
                salt: item['salt'] as String? ?? '',
                hash: item['hash'] as String? ?? '',
                createdAt:
                    DateTime.tryParse(item['createdAt'] as String? ?? '') ??
                    DateTime.now(),
              ),
            );
          }
          return records;
        }
      } catch (_) {
        return const [];
      }
      return const [];
    }
    // Migrate a legacy single PIN into a Default profile.
    final enabled = await _storage.read(key: AppConstants.pinEnabledKey);
    final salt = await _storage.read(key: AppConstants.pinSaltKey);
    final hash = await _storage.read(key: AppConstants.pinHashKey);
    if (enabled == '1' && salt != null && hash != null) {
      final migrated = [
        _ProfileRecord(
          id: 'default',
          name: 'Default',
          salt: salt,
          hash: hash,
          createdAt: DateTime.now(),
        ),
      ];
      await _writeRecords(migrated);
      return migrated;
    }
    return const [];
  }

  Future<void> _writeRecords(List<_ProfileRecord> records) async {
    await _storage.write(
      key: AppConstants.pinProfilesKey,
      value: jsonEncode({
        'version': 1,
        'profiles': [
          for (final r in records)
            {
              'id': r.id,
              'name': r.name,
              'salt': r.salt,
              'hash': r.hash,
              'createdAt': r.createdAt.toUtc().toIso8601String(),
            },
        ],
      }),
    );
    // Mirror the first profile into the legacy keys for compatibility.
    if (records.isEmpty) {
      await _storage.delete(key: AppConstants.pinHashKey);
      await _storage.delete(key: AppConstants.pinSaltKey);
      await _storage.write(key: AppConstants.pinEnabledKey, value: '0');
    } else {
      await _storage.write(
        key: AppConstants.pinSaltKey,
        value: records.first.salt,
      );
      await _storage.write(
        key: AppConstants.pinHashKey,
        value: records.first.hash,
      );
      await _storage.write(key: AppConstants.pinEnabledKey, value: '1');
    }
    _pinEnabledCache = records.isNotEmpty;
  }

  Future<List<PinProfile>> profiles() async {
    try {
      final records = await _readRecords();
      _pinEnabledCache = records.isNotEmpty;
      return records.map((r) => r.toPublic()).toList(growable: false);
    } catch (error) {
      debugPrint('Secure storage unavailable: $error');
      rethrow;
    }
  }

  Future<bool> isPinEnabled() async {
    try {
      final result = (await _readRecords()).isNotEmpty;
      _pinEnabledCache = result;
      return result;
    } catch (error) {
      debugPrint('Secure storage unavailable: $error');
      return _pinEnabledCache ?? false;
    }
  }

  bool get cachedPinEnabled => _pinEnabledCache ?? false;

  String? get activeProfileId => _activeProfileId;

  /// Sets (or changes, when profiles already exist) the PIN. Changes apply
  /// to the currently unlocked profile when known, else the first profile;
  /// with no profiles a "Default" profile is created.
  Future<void> setPin(String pin) async {
    final salt = _randomBytes(16);
    final hash = base64Encode(_derive(pin, salt));
    final saltText = base64Encode(salt);
    final records = await _readRecords();
    if (records.isEmpty) {
      final created = _ProfileRecord(
        id: 'default',
        name: 'Default',
        salt: saltText,
        hash: hash,
        createdAt: DateTime.now(),
      );
      _activeProfileId = created.id;
      await _writeRecords([created]);
      return;
    }
    final index = records.indexWhere((r) => r.id == _activeProfileId);
    final target = index >= 0 ? index : 0;
    final updated = [...records];
    updated[target] = updated[target].copyWith(salt: saltText, hash: hash);
    _activeProfileId = updated[target].id;
    await _writeRecords(updated);
  }

  Future<PinProfile?> verifyPinProfile(String pin) async {
    try {
      final records = await _readRecords();
      for (final record in records) {
        final salt = base64Decode(record.salt);
        final expected = base64Decode(record.hash);
        final actual = _derive(pin, salt);
        if (_constantTimeEquals(expected, actual)) {
          _activeProfileId = record.id;
          return record.toPublic();
        }
      }
      return null;
    } catch (error) {
      debugPrint('PIN verification failed: $error');
      return null;
    }
  }

  Future<bool> verifyPin(String pin) async =>
      await verifyPinProfile(pin) != null;

  Future<PinProfile> addProfile(String name, String pin) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Profile name cannot be empty.');
    final records = await _readRecords();
    if (records.any((r) => r.name.toLowerCase() == clean.toLowerCase())) {
      throw ArgumentError('A profile named "$clean" already exists.');
    }
    final salt = _randomBytes(16);
    final record = _ProfileRecord(
      id: 'p${DateTime.now().microsecondsSinceEpoch}',
      name: clean,
      salt: base64Encode(salt),
      hash: base64Encode(_derive(pin, salt)),
      createdAt: DateTime.now(),
    );
    await _writeRecords([...records, record]);
    return record.toPublic();
  }

  Future<void> renameProfile(String id, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Profile name cannot be empty.');
    final records = await _readRecords();
    await _writeRecords([
      for (final r in records) r.id == id ? r.copyWith(name: clean) : r,
    ]);
  }

  Future<void> removeProfile(String id) async {
    final records = await _readRecords();
    final remaining = [
      for (final r in records)
        if (r.id != id) r,
    ];
    if (_activeProfileId == id) _activeProfileId = null;
    await _writeRecords(remaining);
  }

  Future<void> disablePin() async {
    _activeProfileId = null;
    await _writeRecords(const []);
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
