import '../../core/services/finance_service.dart';
import 'payable_allocation.dart';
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

  int get remainingPaise => FinanceService.instance.remainingPaise(
    originalPaise: originalPaise,
    allocatedPaise: allocatedPaise,
  );

  double get progress {
    if (originalPaise <= 0) return 1;
    final p = allocatedPaise / originalPaise;
    if (p < 0) return 0;
    if (p > 1) return 1;
    return p;
  }

  bool get isSettled => remainingPaise == 0;
}

/// Allocation-aware summary for one repayable receive (borrowed principal).
class PayableSettlementSummary {
  const PayableSettlementSummary({
    required this.originalPaise,
    required this.allocatedPaise,
    required this.allocations,
  });

  final int originalPaise;
  final int allocatedPaise;
  final List<PayableAllocation> allocations;

  int get remainingPaise => FinanceService.instance.remainingPaise(
    originalPaise: originalPaise,
    allocatedPaise: allocatedPaise,
  );

  double get progress {
    if (originalPaise <= 0) return 1;
    final p = allocatedPaise / originalPaise;
    if (p < 0) return 0;
    if (p > 1) return 1;
    return p;
  }

  bool get isSettled => remainingPaise == 0;
}
