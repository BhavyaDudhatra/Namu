import 'receivable_allocation.dart';

class SettlementSummary {
  const SettlementSummary({
    required this.originalPaise,
    required this.allocatedPaise,
    required this.allocations,
  });

  final int originalPaise;
  final int allocatedPaise;
  final List<ReceivableAllocation> allocations;

  int get remainingPaise {
    final v = originalPaise - allocatedPaise;
    return v < 0 ? 0 : v;
  }

  double get progress {
    if (originalPaise <= 0) return 1;
    final p = allocatedPaise / originalPaise;
    if (p < 0) return 0;
    if (p > 1) return 1;
    return p;
  }

  bool get isSettled => remainingPaise == 0;
}
