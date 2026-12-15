/// Links a sent repayment to a repayable receive (borrowed money).
class PayableAllocation {
  const PayableAllocation({
    this.id,
    required this.payableTransactionId,
    required this.repaymentTransactionId,
    required this.allocatedAmountPaise,
    required this.createdAt,
  });

  final int? id;
  final int payableTransactionId;
  final int repaymentTransactionId;
  final int allocatedAmountPaise;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
    'id': id,
    'payable_transaction_id': payableTransactionId,
    'repayment_transaction_id': repaymentTransactionId,
    'allocated_amount_paise': allocatedAmountPaise,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory PayableAllocation.fromMap(Map<String, Object?> map) {
    return PayableAllocation(
      id: (map['id'] as num?)?.toInt(),
      payableTransactionId:
          (map['payable_transaction_id'] as num?)?.toInt() ?? 0,
      repaymentTransactionId:
          (map['repayment_transaction_id'] as num?)?.toInt() ?? 0,
      allocatedAmountPaise:
          (map['allocated_amount_paise'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
          DateTime.now(),
    );
  }
}
