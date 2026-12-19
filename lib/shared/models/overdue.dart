import 'enums.dart';

/// Direction of an explicit money obligation.
enum ObligationDirection { receivable, payable }

extension ObligationDirectionX on ObligationDirection {
  String get label => switch (this) {
    ObligationDirection.receivable => 'Receivable',
    ObligationDirection.payable => 'Payable',
  };

  String get shortLabel => switch (this) {
    ObligationDirection.receivable => 'To get back',
    ObligationDirection.payable => 'To repay',
  };
}

/// Age of a still-unpaid recoverable amount, measured from its effective due
/// date. The effective due date is `due_date`, falling back to the existing
/// `expected_return_date` only when `due_date` is absent.
enum AgingBucket { notDue, overdue0To30, overdue31To60, overdue61Plus }

extension AgingBucketX on AgingBucket {
  String get label => switch (this) {
    AgingBucket.notDue => 'Not Due',
    AgingBucket.overdue0To30 => '0–30 Days Overdue',
    AgingBucket.overdue31To60 => '31–60 Days Overdue',
    AgingBucket.overdue61Plus => '61+ Days Overdue',
  };

  String get shortLabel => switch (this) {
    AgingBucket.notDue => 'Not due',
    AgingBucket.overdue0To30 => '0–30 days',
    AgingBucket.overdue31To60 => '31–60 days',
    AgingBucket.overdue61Plus => '61+ days',
  };

  bool get isOverdue => this != AgingBucket.notDue;
}

/// Status of an individual recoverable transaction relative to today.
enum RecoverableDueStatus { upcoming, noDueDate, overdue }

extension RecoverableDueStatusX on RecoverableDueStatus {
  String get label => switch (this) {
    RecoverableDueStatus.upcoming => 'Upcoming',
    RecoverableDueStatus.noDueDate => 'No due date',
    RecoverableDueStatus.overdue => 'Overdue',
  };
}

/// User-facing due-status filter on the Overdue Management screen.
enum OverdueDueFilter { all, overdue, upcoming, noDueDate }

extension OverdueDueFilterX on OverdueDueFilter {
  String get label => switch (this) {
    OverdueDueFilter.all => 'All statuses',
    OverdueDueFilter.overdue => 'Overdue',
    OverdueDueFilter.upcoming => 'Upcoming',
    OverdueDueFilter.noDueDate => 'No due date',
  };
}

enum OverdueSort { oldestOverdue, highestOutstanding, entityName, dueDate }

extension OverdueSortX on OverdueSort {
  String get label => switch (this) {
    OverdueSort.oldestOverdue => 'Oldest overdue',
    OverdueSort.highestOutstanding => 'Highest outstanding',
    OverdueSort.entityName => 'Entity name',
    OverdueSort.dueDate => 'Due date',
  };
}

/// One recoverable SEND with its allocation-aware remaining amount and dates.
/// Fully settled sends and gifts/expenses are never represented here.
class RecoverableExposure {
  const RecoverableExposure({
    required this.id,
    required this.entityId,
    required this.entityName,
    required this.entityType,
    required this.transactionDate,
    required this.originalPaise,
    required this.allocatedPaise,
    required this.outstandingPaise,
    required this.dueDate,
    required this.expectedReturnDate,
    required this.effectiveDueDate,
    required this.daysOverdue,
    required this.daysPastExpectedReturn,
    required this.agingBucket,
    required this.dueStatus,
    this.direction = ObligationDirection.receivable,
  });

  final int id;
  final int entityId;
  final String entityName;
  final EntityType entityType;
  final DateTime transactionDate;
  final int originalPaise;
  final int allocatedPaise;

  /// Original amount minus linked repayments, never negative.
  final int outstandingPaise;

  final DateTime? dueDate;
  final DateTime? expectedReturnDate;
  final DateTime? effectiveDueDate;

  /// Calendar days past the effective due date; zero when not overdue.
  final int daysOverdue;

  /// Calendar days past the explicitly stored expected-return date.
  final int daysPastExpectedReturn;

  final AgingBucket agingBucket;
  final RecoverableDueStatus dueStatus;

  /// Receivable exposures come from recoverable sends; payable exposures come
  /// from repayable receives (borrowed money).
  final ObligationDirection direction;

  bool get isReceivable => direction == ObligationDirection.receivable;
  bool get isPayable => direction == ObligationDirection.payable;

  bool get isOverdue => daysOverdue > 0;
  bool get isUpcoming => dueStatus == RecoverableDueStatus.upcoming;
  bool get expectedReturnPassed => daysPastExpectedReturn > 0;
  bool get hasExpectedReturn => expectedReturnDate != null;

  String get dueLabel {
    final date = effectiveDueDate;
    if (date == null) return 'No due date';
    if (isOverdue) {
      return '$daysOverdue day${daysOverdue == 1 ? '' : 's'} overdue';
    }
    return 'Due ${_shortDate(date)}';
  }

  String get expectedReturnLabel {
    final term = isPayable ? 'Expected repayment' : 'Expected return';
    final date = expectedReturnDate;
    if (date == null) return 'No $term date';
    if (expectedReturnPassed) {
      return '$term passed $daysPastExpectedReturn '
          'day${daysPastExpectedReturn == 1 ? '' : 's'} ago';
    }
    return '$term ${_shortDate(date)}';
  }

  static String _shortDate(DateTime value) =>
      '${value.day.toString().padLeft(2, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-${value.year}';
}

/// Amounts/counts in each aging bucket. Amounts are the remaining recoverable
/// amount, not the original transaction amount.
class AgingSummary {
  const AgingSummary({
    this.notDuePaise = 0,
    this.overdue0To30Paise = 0,
    this.overdue31To60Paise = 0,
    this.overdue61PlusPaise = 0,
    this.notDueCount = 0,
    this.overdue0To30Count = 0,
    this.overdue31To60Count = 0,
    this.overdue61PlusCount = 0,
  });

  final int notDuePaise;
  final int overdue0To30Paise;
  final int overdue31To60Paise;
  final int overdue61PlusPaise;
  final int notDueCount;
  final int overdue0To30Count;
  final int overdue31To60Count;
  final int overdue61PlusCount;

  int get overduePaise =>
      overdue0To30Paise + overdue31To60Paise + overdue61PlusPaise;

  int get totalPaise => notDuePaise + overduePaise;

  int get overdueCount =>
      overdue0To30Count + overdue31To60Count + overdue61PlusCount;

  int get totalCount => notDueCount + overdueCount;

  int amountFor(AgingBucket bucket) => switch (bucket) {
    AgingBucket.notDue => notDuePaise,
    AgingBucket.overdue0To30 => overdue0To30Paise,
    AgingBucket.overdue31To60 => overdue31To60Paise,
    AgingBucket.overdue61Plus => overdue61PlusPaise,
  };

  int countFor(AgingBucket bucket) => switch (bucket) {
    AgingBucket.notDue => notDueCount,
    AgingBucket.overdue0To30 => overdue0To30Count,
    AgingBucket.overdue31To60 => overdue31To60Count,
    AgingBucket.overdue61Plus => overdue61PlusCount,
  };
}

/// Result of checking a recoverable outstanding amount against an entity's
/// optional credit limit. This never blocks a transaction.
class CreditLimitStatus {
  const CreditLimitStatus({
    required this.creditLimitPaise,
    required this.outstandingPaise,
    required this.availablePaise,
    required this.exceededPaise,
  });

  final int? creditLimitPaise;
  final int outstandingPaise;
  final int availablePaise;
  final int exceededPaise;

  bool get hasLimit => creditLimitPaise != null;
  bool get isExceeded => exceededPaise > 0;
}

/// Per-entity overdue and aging roll-up.
class EntityOverdueSummary {
  const EntityOverdueSummary({
    required this.entityId,
    required this.entityName,
    required this.entityType,
    required this.exposures,
    required this.aging,
    required this.creditLimitStatus,
  });

  final int entityId;
  final String entityName;
  final EntityType entityType;
  final List<RecoverableExposure> exposures;
  final AgingSummary aging;

  /// Warning-only status computed from active recoverable SEND transactions.
  /// Gifts/expenses and settled sends never consume the limit.
  final CreditLimitStatus creditLimitStatus;

  int get outstandingPaise => aging.totalPaise;
  int get overduePaise => aging.overduePaise;
  int get overdueCount => aging.overdueCount;

  List<RecoverableExposure> get receivableExposures =>
      exposures.where((item) => item.isReceivable).toList();
  List<RecoverableExposure> get payableExposures =>
      exposures.where((item) => item.isPayable).toList();

  int get receivableOutstandingPaise => receivableExposures.fold<int>(
    0,
    (sum, item) => sum + item.outstandingPaise,
  );
  int get payableOutstandingPaise =>
      payableExposures.fold<int>(0, (sum, item) => sum + item.outstandingPaise);
  int get receivableOverduePaise => receivableExposures
      .where((item) => item.isOverdue)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);
  int get payableOverduePaise => payableExposures
      .where((item) => item.isOverdue)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);

  int get upcomingDuePaise => exposures
      .where((item) => item.isUpcoming)
      .fold(0, (sum, item) => sum + item.outstandingPaise);
  int get receivableUpcomingDuePaise => receivableExposures
      .where((item) => item.isUpcoming)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);
  int get payableUpcomingDuePaise => payableExposures
      .where((item) => item.isUpcoming)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);

  List<RecoverableExposure> get upcomingExpectedReturns =>
      exposures
          .where((item) => item.hasExpectedReturn && !item.expectedReturnPassed)
          .toList()
        ..sort(
          (a, b) => a.expectedReturnDate!.compareTo(b.expectedReturnDate!),
        );
}

/// All active recoverable exposures plus their derived summaries.
class OverdueSummary {
  const OverdueSummary({
    required this.today,
    required this.exposures,
    required this.aging,
    required this.entities,
  });

  final DateTime today;
  final List<RecoverableExposure> exposures;
  final AgingSummary aging;
  final List<EntityOverdueSummary> entities;

  List<RecoverableExposure> get receivableExposures =>
      exposures.where((item) => item.isReceivable).toList();
  List<RecoverableExposure> get payableExposures =>
      exposures.where((item) => item.isPayable).toList();

  int get totalRecoverableOutstandingPaise => receivableExposures.fold<int>(
    0,
    (sum, item) => sum + item.outstandingPaise,
  );
  int get totalPayableOutstandingPaise =>
      payableExposures.fold<int>(0, (sum, item) => sum + item.outstandingPaise);

  /// Combined overdue across receivables and payables.
  int get totalOverduePaise => aging.overduePaise;
  int get receivableOverduePaise => receivableExposures
      .where((item) => item.isOverdue)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);
  int get payableOverduePaise => payableExposures
      .where((item) => item.isOverdue)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);

  int get overdueTransactionCount => aging.overdueCount;
  int get receivableOverdueTransactionCount =>
      receivableExposures.where((item) => item.isOverdue).length;
  int get payableOverdueTransactionCount =>
      payableExposures.where((item) => item.isOverdue).length;

  int get overdueEntityCount =>
      entities.where((entity) => entity.overduePaise > 0).length;
  int get receivableOverdueEntityCount =>
      entities.where((entity) => entity.receivableOverduePaise > 0).length;
  int get payableOverdueEntityCount =>
      entities.where((entity) => entity.payableOverduePaise > 0).length;

  int get upcomingDuePaise => exposures
      .where((item) => item.isUpcoming)
      .fold(0, (sum, item) => sum + item.outstandingPaise);
  int get receivableUpcomingDuePaise => receivableExposures
      .where((item) => item.isUpcoming)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);
  int get payableUpcomingDuePaise => payableExposures
      .where((item) => item.isUpcoming)
      .fold<int>(0, (sum, item) => sum + item.outstandingPaise);

  RecoverableExposure? get oldestOverdue {
    final items = overdue.toList()
      ..sort((a, b) {
        final byDays = b.daysOverdue.compareTo(a.daysOverdue);
        return byDays != 0
            ? byDays
            : a.transactionDate.compareTo(b.transactionDate);
      });
    return items.isEmpty ? null : items.first;
  }

  List<RecoverableExposure> get overdue =>
      exposures.where((item) => item.isOverdue).toList()
        ..sort((a, b) => b.daysOverdue.compareTo(a.daysOverdue));

  List<RecoverableExposure> get upcoming =>
      exposures.where((item) => item.isUpcoming).toList()..sort((a, b) {
        final aDate = a.effectiveDueDate ?? DateTime(9999);
        final bDate = b.effectiveDueDate ?? DateTime(9999);
        return aDate.compareTo(bDate);
      });

  List<RecoverableExposure> get notDue => exposures
      .where((item) => item.agingBucket == AgingBucket.notDue)
      .toList();

  List<RecoverableExposure> get passedExpectedReturns =>
      exposures.where((item) => item.expectedReturnPassed).toList()..sort(
        (a, b) => b.daysPastExpectedReturn.compareTo(a.daysPastExpectedReturn),
      );

  List<RecoverableExposure> get upcomingExpectedReturns =>
      exposures
          .where((item) => item.hasExpectedReturn && !item.expectedReturnPassed)
          .toList()
        ..sort(
          (a, b) => a.expectedReturnDate!.compareTo(b.expectedReturnDate!),
        );

  /// Entities whose configured recoverable-outstanding ceiling has been
  /// exceeded. Warnings never block recording a transaction.
  List<EntityOverdueSummary> get creditLimitWarnings =>
      entities.where((entity) => entity.creditLimitStatus.isExceeded).toList();
}

const Object _unset = Object();

/// Filter/sort state for the dedicated Overdue Management screen.
class OverdueFilter {
  const OverdueFilter({
    this.entityType,
    this.entityId,
    this.dateFrom,
    this.dateTo,
    this.agingBucket,
    this.dueFilter = OverdueDueFilter.all,
    this.minOutstandingPaise,
    this.maxOutstandingPaise,
    this.direction,
    this.sort = OverdueSort.oldestOverdue,
  });

  final EntityType? entityType;
  final int? entityId;
  final DateTime? dateFrom;
  final DateTime? dateTo;
  final AgingBucket? agingBucket;
  final OverdueDueFilter dueFilter;
  final int? minOutstandingPaise;
  final int? maxOutstandingPaise;
  final ObligationDirection? direction;
  final OverdueSort sort;

  int get activeCount {
    var count = 0;
    if (entityType != null) count++;
    if (entityId != null) count++;
    if (dateFrom != null || dateTo != null) count++;
    if (agingBucket != null) count++;
    if (dueFilter != OverdueDueFilter.all) count++;
    if (minOutstandingPaise != null) count++;
    if (maxOutstandingPaise != null) count++;
    if (direction != null) count++;
    if (sort != OverdueSort.oldestOverdue) count++;
    return count;
  }

  OverdueFilter copyWith({
    Object? entityType = _unset,
    Object? entityId = _unset,
    Object? dateFrom = _unset,
    Object? dateTo = _unset,
    Object? agingBucket = _unset,
    OverdueDueFilter? dueFilter,
    Object? minOutstandingPaise = _unset,
    Object? maxOutstandingPaise = _unset,
    Object? direction = _unset,
    OverdueSort? sort,
  }) {
    return OverdueFilter(
      entityType: identical(entityType, _unset)
          ? this.entityType
          : entityType as EntityType?,
      entityId: identical(entityId, _unset) ? this.entityId : entityId as int?,
      dateFrom: identical(dateFrom, _unset)
          ? this.dateFrom
          : dateFrom as DateTime?,
      dateTo: identical(dateTo, _unset) ? this.dateTo : dateTo as DateTime?,
      agingBucket: identical(agingBucket, _unset)
          ? this.agingBucket
          : agingBucket as AgingBucket?,
      dueFilter: dueFilter ?? this.dueFilter,
      minOutstandingPaise: identical(minOutstandingPaise, _unset)
          ? this.minOutstandingPaise
          : minOutstandingPaise as int?,
      maxOutstandingPaise: identical(maxOutstandingPaise, _unset)
          ? this.maxOutstandingPaise
          : maxOutstandingPaise as int?,
      direction: identical(direction, _unset)
          ? this.direction
          : direction as ObligationDirection?,
      sort: sort ?? this.sort,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is OverdueFilter &&
        other.entityType == entityType &&
        other.entityId == entityId &&
        other.dateFrom == dateFrom &&
        other.dateTo == dateTo &&
        other.agingBucket == agingBucket &&
        other.dueFilter == dueFilter &&
        other.minOutstandingPaise == minOutstandingPaise &&
        other.maxOutstandingPaise == maxOutstandingPaise &&
        other.direction == direction &&
        other.sort == sort;
  }

  @override
  int get hashCode => Object.hash(
    entityType,
    entityId,
    dateFrom,
    dateTo,
    agingBucket,
    dueFilter,
    minOutstandingPaise,
    maxOutstandingPaise,
    direction,
    sort,
  );
}

/// Filtered list plus the unfiltered summary used by the Overdue screen.
class OverdueReport {
  const OverdueReport({
    required this.filter,
    required this.summary,
    required this.transactions,
  });

  final OverdueFilter filter;
  final OverdueSummary summary;
  final List<RecoverableExposure> transactions;
}
