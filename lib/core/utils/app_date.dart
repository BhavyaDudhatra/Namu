import 'package:intl/intl.dart';

import '../constants/app_constants.dart';

/// Date helpers. Dates are stored as ISO `yyyy-MM-dd` strings and times as
/// 24-hour `HH:mm` strings so they sort correctly in SQLite.
class AppDate {
  AppDate._();

  static final DateFormat _displayDate = DateFormat('dd-MM-yyyy');
  static final DateFormat _displayDateShort = DateFormat('dd MMM yyyy');
  static final DateFormat _monthYear = DateFormat('MMMM yyyy');

  static DateTime dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static DateTime today() => dateOnly(DateTime.now());

  static String isoDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  static String isoTime(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:'
      '${value.minute.toString().padLeft(2, '0')}';

  static DateTime? parseIsoDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final parts = value.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    return DateTime(year, month, day);
  }

  static DateTime parseIsoDateOr(Object? value, DateTime fallback) =>
      parseIsoDate(value) ?? fallback;

  static String displayDate(DateTime value) => _displayDate.format(value);

  static String displayDateShort(DateTime value) =>
      _displayDateShort.format(value);

  static String displayMonthYear(DateTime value) => _monthYear.format(value);

  /// Converts stored `HH:mm` to a 12-hour time label such as `09:30 AM`.
  static String displayTime(String? time) {
    final parts = (time ?? '').split(':');
    if (parts.length < 2) return time ?? '';
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return time ?? '';
    final date = DateTime(2000, 1, 1, hour, minute);
    return DateFormat('hh:mm a').format(date);
  }

  static String displayDateTime(DateTime date, String? time) {
    final label = displayDate(date);
    if (time == null || time.isEmpty) return label;
    return '$label · ${displayTime(time)}';
  }

  static DateTime startOfWeek(DateTime value) {
    final date = dateOnly(value);
    return date.subtract(Duration(days: date.weekday - DateTime.monday));
  }

  static DateTime startOfMonth(DateTime value) =>
      DateTime(value.year, value.month, 1);

  static DateTime endOfMonth(DateTime value) =>
      DateTime(value.year, value.month + 1, 0);

  static DateTime startOfYear(DateTime value) => DateTime(value.year, 1, 1);

  static DateTime endOfYear(DateTime value) => DateTime(value.year, 12, 31);

  static bool isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool isSameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;

  static String monthKey(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}';

  static String monthLabel(DateTime value) {
    final month = AppConstants.monthShortNames[value.month - 1];
    return '$month ${value.year.toString().substring(2)}';
  }

  static DateTime monthFromKey(String key, {bool endOfMonth = false}) {
    final parts = key.split('-');
    final year = int.tryParse(parts.first) ?? DateTime.now().year;
    final month = parts.length > 1 ? int.tryParse(parts[1]) ?? 1 : 1;
    return endOfMonth
        ? DateTime(year, month + 1, 0)
        : DateTime(year, month, 1);
  }

  static List<DateTime> lastMonths(int count, {DateTime? from}) {
    final anchor = startOfMonth(from ?? DateTime.now());
    return List.generate(
      count,
      (index) => DateTime(anchor.year, anchor.month - (count - 1 - index), 1),
    );
  }

  static List<DateTime> lastDays(int count, {DateTime? from}) {
    final anchor = dateOnly(from ?? DateTime.now());
    return List.generate(
      count,
      (index) => anchor.subtract(Duration(days: count - 1 - index)),
    );
  }

  static String relativeLabel(DateTime date) {
    final todayDate = today();
    final diff = todayDate.difference(dateOnly(date)).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff > 1 && diff < 7) {
      return DateFormat('EEEE').format(date);
    }
    return displayDate(date);
  }

  /// Friendly label for an entire day header in transaction lists.
  static String dayHeader(DateTime date) {
    final relative = relativeLabel(date);
    if (relative == displayDate(date)) return relative;
    return '$relative · ${displayDate(date)}';
  }

  /// Calendar-day distance between two dates. UTC date-only values are used so
  /// daylight-saving transitions cannot turn a 24-hour day into 23 or 25 hours
  /// and produce an incorrect overdue/aging bucket.
  static int daysBetween(DateTime from, DateTime to) {
    final a = DateTime.utc(from.year, from.month, from.day);
    final b = DateTime.utc(to.year, to.month, to.day);
    return b.difference(a).inDays;
  }

  static bool isBeforeOrSameDay(DateTime a, DateTime b) =>
      !dateOnly(a).isAfter(dateOnly(b));

  static bool isAfterOrSameDay(DateTime a, DateTime b) =>
      !dateOnly(a).isBefore(dateOnly(b));
}
