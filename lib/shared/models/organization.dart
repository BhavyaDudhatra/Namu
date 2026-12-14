/// A user-defined bucket for grouping transactions (for example "Rent" or
/// "Medical"). Categories are optional and never change any balance.
class TransactionCategory {
  const TransactionCategory({
    this.id,
    required this.name,
    this.colorValue,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String name;
  final int? colorValue;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get displayName => name.trim();

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'color_value': colorValue,
    'is_archived': isArchived ? 1 : 0,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
  };

  factory TransactionCategory.fromMap(Map<String, Object?> map) {
    return TransactionCategory(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] as String?) ?? '',
      colorValue: (map['color_value'] as num?)?.toInt(),
      isArchived: ((map['is_archived'] as num?)?.toInt() ?? 0) == 1,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(map['updated_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}

/// A lightweight label attached to transactions. Unlike a category, several
/// tags can be attached to the same entry.
class TransactionTag {
  const TransactionTag({
    this.id,
    required this.name,
    this.colorValue,
    required this.createdAt,
  });

  final int? id;
  final String name;
  final int? colorValue;
  final DateTime createdAt;

  String get displayName => name.trim();

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'color_value': colorValue,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory TransactionTag.fromMap(Map<String, Object?> map) {
    return TransactionTag(
      id: (map['id'] as num?)?.toInt(),
      name: (map['name'] as String?) ?? '',
      colorValue: (map['color_value'] as num?)?.toInt(),
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}

/// Stable palette used by both categories and tags. Values persist as integers
/// so a category keeps its colour across backups and app restarts.
class OrganizationColors {
  OrganizationColors._();

  static const List<int> values = [
    0xFF0E7C66,
    0xFF2563EB,
    0xFF7C3AED,
    0xFFDB2777,
    0xFFEA580C,
    0xFFB45309,
    0xFF0F766E,
    0xFF475569,
  ];

  static int forName(String name) {
    var hash = 0;
    for (final code in name.trim().toLowerCase().codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return values[hash % values.length];
  }
}
