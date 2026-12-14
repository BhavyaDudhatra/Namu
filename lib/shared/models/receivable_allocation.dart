/// Links a received payment to a recoverable send (loan/advance).
class ReceivableAllocation {
  const ReceivableAllocation({
    this.id,
    required this.recoverableTransactionId,
    required this.receiveTransactionId,
    required this.allocatedAmountPaise,
    required this.createdAt,
  });

  final int? id;
  final int recoverableTransactionId;
  final int receiveTransactionId;
  final int allocatedAmountPaise;
  final DateTime createdAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'recoverable_transaction_id': recoverableTransactionId,
        'receive_transaction_id': receiveTransactionId,
        'allocated_amount_paise': allocatedAmountPaise,
        'created_at': createdAt.toUtc().toIso8601String(),
      };

  factory ReceivableAllocation.fromMap(Map<String, Object?> map) {
    return ReceivableAllocation(
      id: (map['id'] as num?)?.toInt(),
      recoverableTransactionId:
          (map['recoverable_transaction_id'] as num?)?.toInt() ?? 0,
      receiveTransactionId:
          (map['receive_transaction_id'] as num?)?.toInt() ?? 0,
      allocatedAmountPaise: (map['allocated_amount_paise'] as num?)?.toInt() ?? 0,
      createdAt:
          DateTime.tryParse(map['created_at'] as String? ?? '')?.toLocal() ??
              DateTime.now(),
    );
  }
}
