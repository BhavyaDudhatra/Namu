import '../models/enums.dart';

const Object _unset = Object();

/// Explicit lending/borrowing obligation filter for transaction history.
enum ObligationFilter {
  all,
  recoverable,
  nonRecoverable,
  repayable,
  nonRepayable,
}

extension ObligationFilterX on ObligationFilter {
  String get label => switch (this) {
    ObligationFilter.all => 'All obligations',
    ObligationFilter.recoverable => 'Recoverable sends',
    ObligationFilter.nonRecoverable => 'Non-recoverable sends',
    ObligationFilter.repayable => 'Repayable receives',
    ObligationFilter.nonRepayable => 'Non-repayable receives',
  };
}

enum TransactionSort { newest, oldest, highestAmount, lowestAmount }

extension TransactionSortX on TransactionSort {
  String get label => switch (this) {
    TransactionSort.newest => 'Newest first',
    TransactionSort.oldest => 'Oldest first',
    TransactionSort.highestAmount => 'Highest amount',
    TransactionSort.lowestAmount => 'Lowest amount',
  };
}

/// All history filters are combined with AND when querying the database.
class TransactionFilter {
  const TransactionFilter({
    this.entityType,
    this.entityId,
    this.transactionType,
    this.paymentMode,
    this.paymentModeKey,
    this.categoryId,
    this.tagId,
    this.dateFrom,
    this.dateTo,
    this.location,
    this.minAmountPaise,
    this.maxAmountPaise,
    this.description,
    this.createdBy,
    this.query = '',
    this.obligation = ObligationFilter.all,
    this.currencyCode,
    this.sort = TransactionSort.newest,
  });

  final EntityType? entityType;
  final int? entityId;
  final TransactionType? transactionType;
  final PaymentMode? paymentMode;

  /// Raw key (built-in enum name or custom name). Takes precedence when set.
  final String? paymentModeKey;
  final int? categoryId;
  final int? tagId;
  final DateTime? dateFrom;
  final DateTime? dateTo;
  final String? location;
  final int? minAmountPaise;
  final int? maxAmountPaise;

  /// Exact (case-insensitive) transaction note — used by the "quick spend
  /// item" filter (Lunch, Tea / coffee, …), whose text becomes the entry's
  /// description when recorded from a quick-spend tile.
  final String? description;

  /// Exact (case-insensitive) virtual-book member name of the creator.
  final String? createdBy;

  final String query;
  final ObligationFilter obligation;
  final String? currencyCode;
  final TransactionSort sort;

  int get activeCount {
    var count = 0;
    if (entityType != null) count++;
    if (entityId != null) count++;
    if (transactionType != null) count++;
    if (paymentMode != null ||
        (paymentModeKey != null && paymentModeKey!.isNotEmpty)) {
      count++;
    }
    if (categoryId != null) count++;
    if (tagId != null) count++;
    if (dateFrom != null || dateTo != null) count++;
    if (location != null && location!.trim().isNotEmpty) count++;
    if (minAmountPaise != null) count++;
    if (maxAmountPaise != null) count++;
    if (description != null && description!.trim().isNotEmpty) count++;
    if (createdBy != null && createdBy!.trim().isNotEmpty) count++;
    if (obligation != ObligationFilter.all) count++;
    if (currencyCode != null) count++;
    return count;
  }

  bool get hasAnyFilter => activeCount > 0 || query.trim().isNotEmpty;

  TransactionFilter copyWith({
    Object? entityType = _unset,
    Object? entityId = _unset,
    Object? transactionType = _unset,
    Object? paymentMode = _unset,
    Object? paymentModeKey = _unset,
    Object? categoryId = _unset,
    Object? tagId = _unset,
    Object? dateFrom = _unset,
    Object? dateTo = _unset,
    Object? location = _unset,
    Object? minAmountPaise = _unset,
    Object? maxAmountPaise = _unset,
    Object? description = _unset,
    Object? createdBy = _unset,
    String? query,
    ObligationFilter? obligation,
    Object? currencyCode = _unset,
    TransactionSort? sort,
  }) {
    return TransactionFilter(
      entityType: identical(entityType, _unset)
          ? this.entityType
          : entityType as EntityType?,
      entityId: identical(entityId, _unset) ? this.entityId : entityId as int?,
      transactionType: identical(transactionType, _unset)
          ? this.transactionType
          : transactionType as TransactionType?,
      paymentMode: identical(paymentMode, _unset)
          ? this.paymentMode
          : paymentMode as PaymentMode?,
      paymentModeKey: identical(paymentModeKey, _unset)
          ? this.paymentModeKey
          : paymentModeKey as String?,
      categoryId: identical(categoryId, _unset)
          ? this.categoryId
          : categoryId as int?,
      tagId: identical(tagId, _unset) ? this.tagId : tagId as int?,
      dateFrom: identical(dateFrom, _unset)
          ? this.dateFrom
          : dateFrom as DateTime?,
      dateTo: identical(dateTo, _unset) ? this.dateTo : dateTo as DateTime?,
      location: identical(location, _unset)
          ? this.location
          : location as String?,
      minAmountPaise: identical(minAmountPaise, _unset)
          ? this.minAmountPaise
          : minAmountPaise as int?,
      maxAmountPaise: identical(maxAmountPaise, _unset)
          ? this.maxAmountPaise
          : maxAmountPaise as int?,
      description: identical(description, _unset)
          ? this.description
          : description as String?,
      createdBy: identical(createdBy, _unset)
          ? this.createdBy
          : createdBy as String?,
      query: query ?? this.query,
      obligation: obligation ?? this.obligation,
      currencyCode: identical(currencyCode, _unset)
          ? this.currencyCode
          : currencyCode as String?,
      sort: sort ?? this.sort,
    );
  }

  TransactionFilter clearedDate() => copyWith(dateFrom: null, dateTo: null);
}

/// Presets for report date ranges (shown in the UI).
enum ReportDatePreset {
  today,
  yesterday,
  thisWeek,
  thisMonth,
  thisYear,
  allTime,
  custom,
}

extension ReportDatePresetX on ReportDatePreset {
  String get label => switch (this) {
    ReportDatePreset.today => 'Today',
    ReportDatePreset.yesterday => 'Yesterday',
    ReportDatePreset.thisWeek => 'This week',
    ReportDatePreset.thisMonth => 'This month',
    ReportDatePreset.thisYear => 'This year',
    ReportDatePreset.allTime => 'All time',
    ReportDatePreset.custom => 'Custom range',
  };
}

/// Date range + entity type filter for the Reports section.
class ReportFilter {
  const ReportFilter({
    this.preset = ReportDatePreset.thisMonth,
    this.customStart,
    this.customEnd,
    this.entityType,
  });

  final ReportDatePreset preset;
  final DateTime? customStart;
  final DateTime? customEnd;
  final EntityType? entityType;

  DateTime get start {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (preset) {
      ReportDatePreset.today => today,
      ReportDatePreset.yesterday => today.subtract(const Duration(days: 1)),
      ReportDatePreset.thisWeek => today.subtract(
        Duration(days: today.weekday - DateTime.monday),
      ),
      ReportDatePreset.thisMonth => DateTime(now.year, now.month, 1),
      ReportDatePreset.thisYear => DateTime(now.year, 1, 1),
      ReportDatePreset.allTime => DateTime(2000, 1, 1),
      ReportDatePreset.custom =>
        customStart ?? DateTime(now.year, now.month, 1),
    };
  }

  DateTime get end {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (preset) {
      ReportDatePreset.today => today,
      ReportDatePreset.yesterday => today.subtract(const Duration(days: 1)),
      ReportDatePreset.thisWeek => today,
      ReportDatePreset.thisMonth => DateTime(now.year, now.month + 1, 0),
      ReportDatePreset.thisYear => DateTime(now.year, 12, 31),
      ReportDatePreset.allTime => today,
      ReportDatePreset.custom => customEnd ?? today,
    };
  }

  String get label {
    if (preset == ReportDatePreset.custom) {
      String two(int v) => v.toString().padLeft(2, '0');
      String fmt(DateTime d) => '${two(d.day)}-${two(d.month)}-${d.year}';
      return '${fmt(start)} to ${fmt(end)}';
    }
    return preset.label;
  }

  Map<String, Object?> toMap() => {
    'preset': preset.name,
    'customStart': customStart?.toIso8601String(),
    'customEnd': customEnd?.toIso8601String(),
    'entityType': entityType?.name,
  };

  factory ReportFilter.fromMap(Map<String, Object?> map) {
    ReportDatePreset presetFor(Object? value) {
      for (final preset in ReportDatePreset.values) {
        if (preset.name == value) return preset;
      }
      return ReportDatePreset.thisMonth;
    }

    EntityType? entityTypeFor(Object? value) {
      for (final type in EntityType.values) {
        if (type.name == value) return type;
      }
      return null;
    }

    return ReportFilter(
      preset: presetFor(map['preset']),
      customStart: DateTime.tryParse(map['customStart'] as String? ?? ''),
      customEnd: DateTime.tryParse(map['customEnd'] as String? ?? ''),
      entityType: entityTypeFor(map['entityType']),
    );
  }

  ReportFilter copyWith({
    ReportDatePreset? preset,
    DateTime? customStart,
    DateTime? customEnd,
    Object? entityType = _unset,
  }) {
    return ReportFilter(
      preset: preset ?? this.preset,
      customStart: customStart ?? this.customStart,
      customEnd: customEnd ?? this.customEnd,
      entityType: identical(entityType, _unset)
          ? this.entityType
          : entityType as EntityType?,
    );
  }
}

/// A named [ReportFilter] persisted in local settings. Relative presets
/// (today/this month/…) keep their meaning when re-applied later; custom
/// ranges store absolute dates.
class SavedReportFilter {
  const SavedReportFilter({required this.name, required this.filter});

  final String name;
  final ReportFilter filter;

  Map<String, Object?> toMap() => {'name': name, 'filter': filter.toMap()};

  factory SavedReportFilter.fromMap(Map<String, Object?> map) {
    final rawFilter = map['filter'];
    return SavedReportFilter(
      name: (map['name'] as String? ?? '').trim(),
      filter: rawFilter is Map
          ? ReportFilter.fromMap(
              rawFilter.map((key, value) => MapEntry(key.toString(), value)),
            )
          : const ReportFilter(),
    );
  }
}
