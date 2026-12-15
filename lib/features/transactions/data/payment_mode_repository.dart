import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../shared/models/enums.dart';
import '../../activity/data/activity_log_repository.dart';

class CustomPaymentMode {
  const CustomPaymentMode({
    this.id,
    required this.name,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final DateTime createdAt;

  String get displayName => name.trim();

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name.trim(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory CustomPaymentMode.fromMap(Map<String, Object?> map) {
    return CustomPaymentMode(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] as String?) ?? '',
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}

/// Custom (user-defined) payment modes. Built-in modes remain in [PaymentMode].
class PaymentModeRepository {
  PaymentModeRepository(this._database, this._activity);

  final AppDatabase _database;
  final ActivityLogRepository _activity;

  Future<List<CustomPaymentMode>> all() async {
    final db = await _database.database;
    final rows = await db.query(
      'payment_modes',
      orderBy: 'name COLLATE NOCASE ASC',
    );
    return rows.map(CustomPaymentMode.fromMap).toList();
  }

  Future<CustomPaymentMode?> byName(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    final db = await _database.database;
    final rows = await db.query(
      'payment_modes',
      where: 'name = ? COLLATE NOCASE',
      whereArgs: [clean],
      limit: 1,
    );
    return rows.isEmpty ? null : CustomPaymentMode.fromMap(rows.first);
  }

  bool _conflictsWithBuiltIn(String name) {
    final lower = name.trim().toLowerCase();
    for (final mode in PaymentMode.values) {
      if (mode.name.toLowerCase() == lower ||
          mode.label.toLowerCase() == lower) {
        return true;
      }
    }
    return false;
  }

  Future<int> create(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError('Payment mode name cannot be empty.');
    }
    if (_conflictsWithBuiltIn(clean)) {
      throw ArgumentError('"$clean" is already a built-in payment mode.');
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final db = await _database.database;
    try {
      return await db.transaction<int>((txn) async {
        final id = await txn.insert('payment_modes', {
          'name': clean,
          'created_at': now,
        });
        await _activity.log(
          action: 'payment_mode.created',
          description: 'Created payment mode $clean',
          executor: txn,
        );
        return id;
      });
    } on DatabaseException {
      throw ArgumentError('A payment mode named "$clean" already exists.');
    }
  }

  Future<void> delete(int id) async {
    final db = await _database.database;
    await db.transaction((txn) async {
      await txn.delete('payment_modes', where: 'id = ?', whereArgs: [id]);
      await _activity.log(
        action: 'payment_mode.deleted',
        description: 'Deleted payment mode #$id',
        executor: txn,
      );
    });
  }

  /// Returns the stored key for [name], creating a custom mode when needed.
  /// Built-in names/labels resolve to the built-in enum key.
  Future<String> resolveOrCreate(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return PaymentMode.other.name;
    for (final mode in PaymentMode.values) {
      if (mode.name.toLowerCase() == clean.toLowerCase() ||
          mode.label.toLowerCase() == clean.toLowerCase()) {
        return mode.name;
      }
    }
    final existing = await byName(clean);
    if (existing != null) return existing.displayName;
    await create(clean);
    return clean;
  }
}

class PaymentModeOption {
  const PaymentModeOption({required this.key, required this.label});
  final String key;
  final String label;
}

List<PaymentModeOption> buildPaymentModeOptions(
  List<CustomPaymentMode> custom,
) {
  final options = <PaymentModeOption>[
    for (final mode in PaymentMode.values)
      PaymentModeOption(key: mode.name, label: mode.label),
  ];
  final seen = options.map((e) => e.key.toLowerCase()).toSet();
  for (final mode in custom) {
    final key = mode.displayName;
    final lower = key.toLowerCase();
    if (key.isEmpty || seen.contains(lower)) continue;
    seen.add(lower);
    options.add(PaymentModeOption(key: key, label: key));
  }
  return options;
}
