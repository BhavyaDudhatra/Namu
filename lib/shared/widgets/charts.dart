import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/app_date.dart';
import '../../core/utils/money.dart';
import '../models/overdue.dart';
import '../models/report_data.dart';

class MonthlySendReceiveChart extends StatelessWidget {
  const MonthlySendReceiveChart({super.key, required this.points});

  final List<MonthAmountPoint> points;

  @override
  Widget build(BuildContext context) {
    final hasData = points.any((point) => point.totalPaise > 0);
    final values = points
        .expand((point) => [point.sentPaise / 100, point.receivedPaise / 100])
        .fold<double>(0, math.max);
    final maxValue = values <= 0 ? 100.0 : values * 1.22;

    return Semantics(
      label: _semanticsLabel(),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Legend(
            items: [
              _LegendItem('Sent', AppColors.negative(context)),
              _LegendItem('Received', AppColors.positive(context)),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 168,
            child: hasData
                ? BarChart(
                    BarChartData(
                      maxY: maxValue,
                      minY: 0,
                      alignment: BarChartAlignment.spaceAround,
                      barTouchData: BarTouchData(
                        enabled: true,
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipColor: (_) => AppColors.ink,
                          getTooltipItem: (group, groupIndex, rod, rodIndex) =>
                              BarTooltipItem(
                                rod.toY <= 0
                                    ? ''
                                    : Money.format((rod.toY * 100).round()),
                                const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();
                              if (index < 0 || index >= points.length) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 7),
                                child: Text(
                                  AppDate.monthLabel(points[index].month)
                                      .split(' ')
                                      .first,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: AppColors.muted(context),
                                        fontSize: 10,
                                      ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: maxValue / 3,
                        getDrawingHorizontalLine: (value) => FlLine(
                          color: AppColors.lineColor(context),
                          strokeWidth: 0.7,
                          dashArray: const [4, 4],
                        ),
                      ),
                      borderData: FlBorderData(show: false),
                      barGroups: [
                        for (var index = 0; index < points.length; index++)
                          BarChartGroupData(
                            x: index,
                            barsSpace: 4,
                            barRods: [
                              BarChartRodData(
                                toY: points[index].sentPaise / 100,
                                color: AppColors.negative(context),
                                width: 8,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              BarChartRodData(
                                toY: points[index].receivedPaise / 100,
                                color: AppColors.positive(context),
                                width: 8,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ],
                          ),
                      ],
                    ),
                  )
                : _ChartEmpty(
                    message: 'Send or receive money to see your monthly trend.',
                  ),
          ),
        ],
      ),
    );
  }

  String _semanticsLabel() {
    if (points.isEmpty) return 'No monthly sent or received data.';
    final parts = points.map(
      (point) =>
          '${AppDate.displayMonthYear(point.month)}: '
          'sent ${Money.format(point.sentPaise)}, '
          'received ${Money.format(point.receivedPaise)}',
    );
    return 'Monthly sent versus received. ${parts.join('. ')}.';
  }
}

class DailyActivityChart extends StatelessWidget {
  const DailyActivityChart({super.key, required this.points});

  final List<DayActivityPoint> points;

  @override
  Widget build(BuildContext context) {
    final hasData = points.any((point) => point.count > 0);
    final maxCount = points.fold<int>(0, (max, p) => math.max(max, p.count));
    return Semantics(
      label: _semanticsLabel(),
      excludeSemantics: true,
      child: SizedBox(
        height: 150,
        child: hasData
            ? LineChart(
                LineChartData(
                  minX: 0,
                  maxX: (points.length - 1).toDouble(),
                  minY: 0,
                  maxY: math.max(2, maxCount + 1).toDouble(),
                  lineTouchData: const LineTouchData(enabled: false),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 1,
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: AppColors.lineColor(context),
                      strokeWidth: 0.7,
                      dashArray: const [4, 4],
                    ),
                  ),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: math.max(
                          1,
                          (points.length / 4).floorToDouble(),
                        ),
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 || index >= points.length) {
                            return const SizedBox.shrink();
                          }
                          final date = points[index].date;
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${date.day}/${date.month}',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: AppColors.muted(context),
                                    fontSize: 9.5,
                                  ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (var index = 0; index < points.length; index++)
                          FlSpot(
                            index.toDouble(),
                            points[index].count.toDouble(),
                          ),
                      ],
                      isCurved: true,
                      curveSmoothness: 0.28,
                      color: Theme.of(context).colorScheme.primary,
                      barWidth: 2.4,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Theme.of(context).colorScheme.primary
                                .withValues(alpha: 0.20),
                            Theme.of(context).colorScheme.primary
                                .withValues(alpha: 0.01),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : _ChartEmpty(
                message: 'Your transaction activity will appear here.',
              ),
      ),
    );
  }

  String _semanticsLabel() {
    if (points.isEmpty) return 'No daily activity data.';
    final total = points.fold<int>(0, (sum, point) => sum + point.count);
    final busiest = points.reduce((a, b) => b.count > a.count ? b : a);
    return 'Daily activity: $total transactions in total. '
        'Busiest day ${AppDate.displayDate(busiest.date)} '
        'with ${busiest.count} transactions.';
  }
}

class PaymentModeDonut extends StatelessWidget {
  const PaymentModeDonut({super.key, required this.modes});

  final List<PaymentModeAmount> modes;

  static const List<Color> _colors = [
    Color(0xFF0E7C66),
    Color(0xFFC9A227),
    Color(0xFF3478B8),
    Color(0xFFD4644A),
    Color(0xFF7A5FA8),
    Color(0xFF4C8C8A),
    Color(0xFF8C7B62),
  ];

  @override
  Widget build(BuildContext context) {
    if (modes.isEmpty || modes.every((mode) => mode.amountPaise == 0)) {
      return const SizedBox(
        height: 150,
        child: _ChartEmpty(
          message: 'Payment mode usage will appear after your first entry.',
        ),
      );
    }
    final total = modes.fold<int>(0, (sum, mode) => sum + mode.amountPaise);
    return Semantics(
      label: _semanticsLabel(total),
      excludeSemantics: true,
      child: Row(
        children: [
          SizedBox(
            width: 142,
            height: 142,
            child: PieChart(
              PieChartData(
                centerSpaceRadius: 40,
                sectionsSpace: 3,
                startDegreeOffset: -90,
                sections: [
                  for (var index = 0; index < modes.length; index++)
                    PieChartSectionData(
                      value: modes[index].amountPaise.toDouble(),
                      color: _colors[index % _colors.length],
                      radius: 26,
                      showTitle: false,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < modes.length && index < 5; index++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: _colors[index % _colors.length],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            modes[index].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        Text(
                          total == 0
                              ? '0%'
                              : '${(modes[index].amountPaise / total * 100).round()}%',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppColors.muted(context),
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _semanticsLabel(int total) {
    if (total <= 0) return 'No payment mode data.';
    final parts = modes
        .where((mode) => mode.amountPaise > 0)
        .map(
          (mode) =>
              '${mode.label} ${(mode.amountPaise / total * 100).round()}%',
        );
    return 'Payment mode usage. ${parts.join(', ')}.';
  }
}

/// Compact horizontal bar chart for the four required aging buckets.
class AgingBucketsChart extends StatelessWidget {
  const AgingBucketsChart({super.key, required this.summary});

  final AgingSummary summary;

  static const _buckets = <AgingBucket>[
    AgingBucket.notDue,
    AgingBucket.overdue0To30,
    AgingBucket.overdue31To60,
    AgingBucket.overdue61Plus,
  ];

  Color _color(AgingBucket bucket) => switch (bucket) {
    AgingBucket.notDue => AppColors.emerald,
    AgingBucket.overdue0To30 => AppColors.warning,
    AgingBucket.overdue31To60 => AppColors.send,
    AgingBucket.overdue61Plus => AppColors.danger,
  };

  @override
  Widget build(BuildContext context) {
    if (summary.totalPaise <= 0) {
      return const SizedBox(
        height: 120,
        child: _ChartEmpty(
          message: 'Outstanding recoverable amounts will appear here.',
        ),
      );
    }
    final max = _buckets.fold<int>(
      0,
      (value, bucket) => math.max(value, summary.amountFor(bucket)),
    );
    return Semantics(
      label: _semanticsLabel(),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final bucket in _buckets) ...[
            Row(
              children: [
                SizedBox(
                  width: 118,
                  child: Text(
                    bucket.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppColors.muted(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: max == 0 ? 0 : summary.amountFor(bucket) / max,
                      minHeight: 9,
                      backgroundColor: AppColors.lineColor(context),
                      valueColor: AlwaysStoppedAnimation<Color>(_color(bucket)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 74,
                  child: Text(
                    Money.compact(summary.amountFor(bucket)),
                    textAlign: TextAlign.right,
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(126, 2, 84, 10),
              child: Text(
                '${summary.countFor(bucket)} '
                '${summary.countFor(bucket) == 1 ? 'entry' : 'entries'}',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.muted(context), fontSize: 9.5),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _semanticsLabel() {
    final parts = _buckets.map(
      (bucket) =>
          '${bucket.label}: ${Money.format(summary.amountFor(bucket))} '
          '(${summary.countFor(bucket)} entries)',
    );
    return 'Outstanding aging. ${parts.join('. ')}.';
  }
}

class _ChartEmpty extends StatelessWidget {
  const _ChartEmpty({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppColors.muted(context), height: 1.4),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.items});

  final List<_LegendItem> items;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [
        for (final item in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: item.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                item.label,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.muted(context)),
              ),
            ],
          ),
      ],
    );
  }
}

class _LegendItem {
  const _LegendItem(this.label, this.color);

  final String label;
  final Color color;
}
