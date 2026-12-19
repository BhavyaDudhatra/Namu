import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/app_date.dart';
import '../models/enums.dart';
import '../models/ledger_entity.dart';
import '../models/ledger_transaction.dart';
import 'common.dart';

/// Title for a transaction tile: the note (what the money was for) when one
/// exists, with the entity in parentheses next to it; otherwise the entity
/// name (or the direction label inside an entity's own history).
String _titleText(LedgerTransaction transaction, bool showEntity) {
  final description = transaction.description?.trim() ?? '';
  if (description.isNotEmpty) {
    return showEntity
        ? '$description (${transaction.entityName})'
        : description;
  }
  return showEntity ? transaction.entityName : transaction.type.sentenceLabel;
}

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    super.key,
    required this.transaction,
    this.onTap,
    this.showEntity = true,
    this.showDate = true,
    this.trailing,
    this.dense = false,
  });

  final LedgerTransaction transaction;
  final VoidCallback? onTap;
  final bool showEntity;
  final bool showDate;
  final Widget? trailing;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final sent = transaction.isSend;
    final color = sent
        ? AppColors.negative(context)
        : AppColors.positive(context);
    final icon = sent ? Icons.north_east_rounded : Icons.south_west_rounded;
    final subtitleParts = <String>[
      transaction.obligationLabel,
      if (transaction.hasCreator) 'by ${transaction.createdBy!.trim()}',
      transaction.paymentModeLabel,
      if (transaction.location?.trim().isNotEmpty ?? false)
        transaction.location!.trim(),
      if (showDate) AppDate.displayDate(transaction.date),
    ];

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: dense ? 9 : 12),
        child: Row(
          children: [
            Container(
              width: dense ? 34 : 42,
              height: dense ? 34 : 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(dense ? 10 : 13),
              ),
              child: Icon(
                icon,
                color: color,
                size: dense ? 18 : 21,
                semanticLabel: sent ? 'Sent' : 'Received',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          // The note says what the money was for, so it is
                          // the title (e.g. "Tea / coffee (General)") rather
                          // than hiding it under the entity name. Entries
                          // without a note keep the entity/type as title.
                          _titleText(transaction, showEntity),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitleParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: AppColors.muted(context),
                      fontSize: dense ? 10.5 : 11.5,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            trailing ??
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      transaction.amountPaise,
                      showSign: true,
                      color: color,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      transaction.type.label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppColors.muted(context),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
          ],
        ),
      ),
    );
  }
}

class EntityTile extends StatelessWidget {
  const EntityTile({
    super.key,
    required this.ledger,
    this.onTap,
    this.trailing,
    this.showType = true,
  });

  final EntityLedger ledger;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool showType;

  @override
  Widget build(BuildContext context) {
    final entity = ledger.entity;
    final statusColor = switch (ledger.status) {
      BalanceStatus.toGet => AppColors.positive(context),
      BalanceStatus.toGive => AppColors.negative(context),
      BalanceStatus.settled => AppColors.muted(context),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            EntityAvatar(
              name: entity.displayName,
              type: entity.type,
              archived: entity.isArchived,
              size: 44,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entity.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      if (entity.isArchived) ...[
                        const SizedBox(width: 6),
                        const ArchivedPill(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (showType) ...[
                        Text(
                          entity.type.label,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppColors.muted(context),
                                fontSize: 11,
                              ),
                        ),
                        Text(
                          ' · ',
                          style: TextStyle(color: AppColors.muted(context)),
                        ),
                      ],
                      Text(
                        '${ledger.transactionCount} '
                        '${ledger.transactionCount == 1 ? 'entry' : 'entries'}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.muted(context),
                          fontSize: 11,
                        ),
                      ),
                      if (entity.hasCreator) ...[
                        Text(
                          ' · ',
                          style: TextStyle(color: AppColors.muted(context)),
                        ),
                        Flexible(
                          child: Text(
                            'by ${entity.createdBy!.trim()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppColors.muted(context),
                                  fontSize: 11,
                                ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            trailing ??
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      ledger.outstandingPaise.abs(),
                      color: statusColor,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      ledger.status.shortLabel,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: statusColor, fontSize: 10),
                    ),
                  ],
                ),
          ],
        ),
      ),
    );
  }
}
