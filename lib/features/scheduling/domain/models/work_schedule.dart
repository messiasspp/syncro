import '../services/interval_math.dart';
import 'event_type.dart';
import 'time_range.dart';

/// Models the user's primary work commitments and boundary configurations.
///
/// Supports both a uniform schedule (`workDays` + `startHour..endHour`) and
/// rich per-day / multi-shift windows ([customDayWindows]) along with an active
/// awake boundary ([wakingHour]..[sleepHour]) for off-work & flexible events.
class WorkSchedule {
  final Set<int> workDays;
  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
  final List<DayTimeWindow> customDayWindows;
  final int wakingHour;
  final int wakingMinute;
  final int sleepHour;
  final int sleepMinute;

  const WorkSchedule({
    this.workDays = const {
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
    },
    this.startHour = 8,
    this.startMinute = 0,
    this.endHour = 18,
    this.endMinute = 0,
    this.customDayWindows = const [],
    this.wakingHour = 7,
    this.wakingMinute = 0,
    this.sleepHour = 23,
    this.sleepMinute = 0,
  });

  /// Constructs a [WorkSchedule] from explicit per-day/multi-shift [windows].
  ///
  /// When [windows] is empty, creates a cleared schedule with zero workdays.
  factory WorkSchedule.fromDayWindows({
    required List<DayTimeWindow> windows,
    int wakingHour = 7,
    int wakingMinute = 0,
    int sleepHour = 23,
    int sleepMinute = 0,
  }) {
    final valid = windows.where((w) {
      final s = w.startHour * 60 + w.startMinute;
      final e = w.endHour * 60 + w.endMinute;
      return w.dayOfWeek >= DateTime.monday &&
          w.dayOfWeek <= DateTime.sunday &&
          e > s;
    }).toList()
      ..sort((a, b) {
        final dayCmp = a.dayOfWeek.compareTo(b.dayOfWeek);
        if (dayCmp != 0) return dayCmp;
        final startCmp = (a.startHour * 60 + a.startMinute)
            .compareTo(b.startHour * 60 + b.startMinute);
        if (startCmp != 0) return startCmp;
        return (a.endHour * 60 + a.endMinute)
            .compareTo(b.endHour * 60 + b.endMinute);
      });

    if (valid.isEmpty) {
      return WorkSchedule(
        workDays: const {},
        startHour: 8,
        startMinute: 0,
        endHour: 18,
        endMinute: 0,
        customDayWindows: const [],
        wakingHour: wakingHour,
        wakingMinute: wakingMinute,
        sleepHour: sleepHour,
        sleepMinute: sleepMinute,
      );
    }

    int minStart = 24 * 60;
    int maxEnd = 0;
    final days = <int>{};
    for (final w in valid) {
      days.add(w.dayOfWeek);
      final s = w.startHour * 60 + w.startMinute;
      final e = w.endHour * 60 + w.endMinute;
      if (s < minStart) minStart = s;
      if (e > maxEnd) maxEnd = e;
    }

    return WorkSchedule(
      workDays: Set.unmodifiable(days),
      startHour: minStart ~/ 60,
      startMinute: minStart % 60,
      endHour: maxEnd ~/ 60,
      endMinute: maxEnd % 60,
      customDayWindows: List.unmodifiable(valid),
      wakingHour: wakingHour,
      wakingMinute: wakingMinute,
      sleepHour: sleepHour,
      sleepMinute: sleepMinute,
    );
  }

  WorkSchedule copyWith({
    Set<int>? workDays,
    int? startHour,
    int? startMinute,
    int? endHour,
    int? endMinute,
    List<DayTimeWindow>? customDayWindows,
    int? wakingHour,
    int? wakingMinute,
    int? sleepHour,
    int? sleepMinute,
  }) {
    return WorkSchedule(
      workDays: workDays ?? this.workDays,
      startHour: startHour ?? this.startHour,
      startMinute: startMinute ?? this.startMinute,
      endHour: endHour ?? this.endHour,
      endMinute: endMinute ?? this.endMinute,
      customDayWindows: customDayWindows ?? this.customDayWindows,
      wakingHour: wakingHour ?? this.wakingHour,
      wakingMinute: wakingMinute ?? this.wakingMinute,
      sleepHour: sleepHour ?? this.sleepHour,
      sleepMinute: sleepMinute ?? this.sleepMinute,
    );
  }

  /// Active working weekdays (from [customDayWindows] when set, else [workDays]).
  Set<int> get effectiveWorkDays => customDayWindows.isNotEmpty
      ? customDayWindows.map((w) => w.dayOfWeek).toSet()
      : workDays;

  /// True when zero workdays are configured.
  bool get isEmpty => effectiveWorkDays.isEmpty;

  /// True when active days have multiple shifts or different hours per day.
  bool get hasCustomPerDayShifts {
    final days = effectiveWorkDays;
    if (days.isEmpty) return false;
    for (final day in days) {
      final list = windowsForWeekday(day);
      if (list.length != 1) return true;
      final w = list.first;
      if (w.startHour != startHour ||
          w.startMinute != startMinute ||
          w.endHour != endHour ||
          w.endMinute != endMinute) {
        return true;
      }
    }
    return false;
  }

  /// Total scheduled working hours across the week (overlapping blocks merged).
  double get totalWeeklyWorkHours {
    var totalMinutes = 0;
    // Fixed Monday anchor (2026-01-05 is a Monday)
    final monday = DateTime(2026, 1, 5);
    for (final day in effectiveWorkDays) {
      final date = monday.add(Duration(days: day - DateTime.monday));
      for (final range in getWorkWindows(date)) {
        totalMinutes += range.duration.inMinutes;
      }
    }
    return totalMinutes / 60.0;
  }

  /// Returns configured shift windows for [weekday] (`1` = Mon .. `7` = Sun).
  List<DayTimeWindow> windowsForWeekday(int weekday) {
    if (customDayWindows.isNotEmpty) {
      final list =
          customDayWindows.where((w) => w.dayOfWeek == weekday).toList()
            ..sort((a, b) {
              final sCmp = (a.startHour * 60 + a.startMinute)
                  .compareTo(b.startHour * 60 + b.startMinute);
              if (sCmp != 0) return sCmp;
              return (a.endHour * 60 + a.endMinute)
                  .compareTo(b.endHour * 60 + b.endMinute);
            });
      return list;
    }
    if (!workDays.contains(weekday)) return const [];
    final s = startHour * 60 + startMinute;
    final e = endHour * 60 + endMinute;
    if (e <= s) return const [];
    return [
      DayTimeWindow(
        dayOfWeek: weekday,
        startHour: startHour,
        startMinute: startMinute,
        endHour: endHour,
        endMinute: endMinute,
      ),
    ];
  }

  /// Checks if [date] is designated as a working day.
  bool isWorkDay(DateTime date) => effectiveWorkDays.contains(date.weekday);

  /// Returns merged, sorted work intervals for [date] (empty on non-work days).
  List<TimeRange> getWorkWindows(DateTime date) {
    final windows = windowsForWeekday(date.weekday);
    if (windows.isEmpty) return const [];
    final ranges = windows.map((w) => w.toTimeRange(date)).toList();
    return IntervalMath.mergeOverlapping(ranges);
  }

  /// Returns the bounding work hours interval for [date], or null if non-work day.
  TimeRange? getWorkWindow(DateTime date) {
    final windows = getWorkWindows(date);
    if (windows.isEmpty) return null;
    return TimeRange(start: windows.first.start, end: windows.last.end);
  }

  /// Returns the awake/active window for [date] (falling back to 07:00–23:00 if invalid).
  TimeRange getActiveDayWindow(
    DateTime date, {
    int? wakingHourOverride,
    int? sleepHourOverride,
  }) {
    final wH = wakingHourOverride ?? wakingHour;
    final wM = wakingHourOverride != null ? 0 : wakingMinute;
    final sH = sleepHourOverride ?? sleepHour;
    final sM = sleepHourOverride != null ? 0 : sleepMinute;

    final startTotal = wH * 60 + wM;
    final endTotal = sH * 60 + sM;
    if (endTotal <= startTotal) {
      return TimeRange(
        start: DateTime(date.year, date.month, date.day, 7, 0),
        end: DateTime(date.year, date.month, date.day, 23, 0),
      );
    }
    return TimeRange(
      start: DateTime(date.year, date.month, date.day, wH, wM),
      end: DateTime(date.year, date.month, date.day, sH, sM),
    );
  }

  /// Returns the allowable waking off-work windows for personal events on [date],
  /// subtracting all configured work shift blocks from the active day window.
  List<TimeRange> getOffWorkWindows(
    DateTime date, {
    int? wakingHour,
    int? sleepHour,
  }) {
    final active = getActiveDayWindow(
      date,
      wakingHourOverride: wakingHour,
      sleepHourOverride: sleepHour,
    );
    final work = getWorkWindows(date);
    if (work.isEmpty) {
      return [active];
    }
    return IntervalMath.subtractIntervals(available: [active], busy: work);
  }
}
