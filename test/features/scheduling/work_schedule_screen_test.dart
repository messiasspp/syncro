import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncro/features/scheduling/data/calendar/calendar_client.dart';
import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/domain/models/event_type.dart';
import 'package:syncro/features/scheduling/domain/models/time_range.dart';
import 'package:syncro/features/scheduling/domain/models/work_schedule.dart';
import 'package:syncro/features/scheduling/domain/services/backup_service.dart';
import 'package:syncro/features/scheduling/domain/services/slot_finder.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/features/scheduling/presentation/screens/work_schedule_screen.dart';
import 'package:syncro/main.dart';

void main() {
  group('WorkSchedule multi-shift & clearable model', () {
    test('split shift yields 2 work windows and 3 off-work windows per day', () {
      final schedule = WorkSchedule.fromDayWindows(
        windows: [
          for (final day in const [
            DateTime.monday,
            DateTime.tuesday,
            DateTime.wednesday,
            DateTime.thursday,
            DateTime.friday,
          ]) ...[
            DayTimeWindow(dayOfWeek: day, startHour: 8, endHour: 12),
            DayTimeWindow(dayOfWeek: day, startHour: 14, endHour: 18),
          ],
        ],
        wakingHour: 7,
        sleepHour: 22,
      );

      final monday = DateTime(2026, 12, 7);
      final workWindows = schedule.getWorkWindows(monday);
      final offWorkWindows = schedule.getOffWorkWindows(monday);

      expect(schedule.hasCustomPerDayShifts, isTrue);
      expect(schedule.totalWeeklyWorkHours, 40.0);
      expect(workWindows.length, 2);
      expect(workWindows[0].start.hour, 8);
      expect(workWindows[0].end.hour, 12);
      expect(workWindows[1].start.hour, 14);
      expect(workWindows[1].end.hour, 18);

      expect(offWorkWindows.length, 3);
      expect(offWorkWindows[0].start.hour, 7);
      expect(offWorkWindows[0].end.hour, 8);
      expect(offWorkWindows[1].start.hour, 12);
      expect(offWorkWindows[1].end.hour, 14);
      expect(offWorkWindows[2].start.hour, 18);
      expect(offWorkWindows[2].end.hour, 22);
    });

    test('cleared schedule has zero workdays and full active off-work window',
        () {
      final cleared = WorkSchedule.fromDayWindows(
        windows: const [],
        wakingHour: 8,
        sleepHour: 21,
      );

      final monday = DateTime(2026, 12, 7);
      expect(cleared.isEmpty, isTrue);
      expect(cleared.effectiveWorkDays, isEmpty);
      expect(cleared.getWorkWindows(monday), isEmpty);
      expect(cleared.getWorkWindow(monday), isNull);

      final offWork = cleared.getOffWorkWindows(monday);
      expect(offWork.length, 1);
      expect(offWork.first.start.hour, 8);
      expect(offWork.first.end.hour, 21);
    });

    test('SlotFinder skips lunch break for workHoursOnly and includes it for outsideWorkHours',
        () {
      final schedule = WorkSchedule.fromDayWindows(
        windows: const [
          DayTimeWindow(dayOfWeek: DateTime.monday, startHour: 8, endHour: 12),
          DayTimeWindow(dayOfWeek: DateTime.monday, startHour: 14, endHour: 18),
        ],
        wakingHour: 7,
        sleepHour: 20,
      );

      final searchRange = TimeRange(
        start: DateTime(2026, 12, 7, 0, 0),
        end: DateTime(2026, 12, 7, 23, 59),
      );

      const workEventType = EventType(
        id: 'et-work',
        name: 'Clinic',
        workHoursConstraint: WorkHoursConstraint.workHoursOnly,
        minDuration: Duration(minutes: 60),
        maxDuration: Duration(minutes: 60),
      );

      final workSlots = SlotFinder.findCandidateSlots(
        searchRange: searchRange,
        eventType: workEventType,
        workSchedule: schedule,
      );
      expect(
        workSlots.any((s) => s.start.hour == 12 || s.start.hour == 13),
        isFalse,
      );
      expect(workSlots.any((s) => s.start.hour == 8), isTrue);
      expect(workSlots.any((s) => s.start.hour == 14), isTrue);

      const personalEventType = EventType(
        id: 'et-personal',
        name: 'Personal',
        workHoursConstraint: WorkHoursConstraint.outsideWorkHours,
        minDuration: Duration(minutes: 60),
        maxDuration: Duration(minutes: 60),
      );

      final personalSlots = SlotFinder.findCandidateSlots(
        searchRange: searchRange,
        eventType: personalEventType,
        workSchedule: schedule,
      );
      expect(personalSlots.any((s) => s.start.hour == 12), isTrue);
      expect(personalSlots.any((s) => s.start.hour == 13), isTrue);
      expect(personalSlots.any((s) => s.start.hour >= 20), isFalse);
    });

    test('BackupService round-trips customDayWindows and awake hours', () async {
      final repo1 = InMemorySchedulingRepository();
      final original = WorkSchedule.fromDayWindows(
        windows: const [
          DayTimeWindow(dayOfWeek: DateTime.monday, startHour: 9, endHour: 12),
          DayTimeWindow(dayOfWeek: DateTime.monday, startHour: 13, endHour: 17),
        ],
        wakingHour: 6,
        wakingMinute: 30,
        sleepHour: 22,
        sleepMinute: 15,
      );
      await repo1.saveWorkSchedule(original);

      const backup = BackupService();
      final json = await backup.exportBackupJson(repo1);

      final repo2 = InMemorySchedulingRepository();
      await backup.importBackupJson(repo2, json);
      final restored = await repo2.getWorkSchedule();

      expect(restored.effectiveWorkDays, {DateTime.monday});
      expect(restored.customDayWindows.length, 2);
      expect(restored.wakingHour, 6);
      expect(restored.wakingMinute, 30);
      expect(restored.sleepHour, 22);
      expect(restored.sleepMinute, 15);
    });
  });

  group('WorkScheduleScreen UI', () {
    testWidgets(
        'opens from Settings, applies Split w/ Lunch preset, and persists shifts; Clear All saves 0 workdays',
        (WidgetTester tester) async {
      final repo = InMemorySchedulingRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(
              InMemoryCalendarClient(initialCalendars: const []),
            ),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Navigate to Settings tab and open WorkScheduleScreen
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Edit Workdays & Hours'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text('Edit Workdays & Hours')),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit Workdays & Hours'));
      await tester.pumpAndSettle();

      expect(find.byType(WorkScheduleScreen), findsOneWidget);

      // Apply Split w/ Lunch preset and Save
      await tester.tap(find.text('Split w/ Lunch'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Work Schedule'));
      await tester.pumpAndSettle();

      final savedSplit = await repo.getWorkSchedule();
      expect(savedSplit.customDayWindows.length, 10);
      expect(savedSplit.totalWeeklyWorkHours, 40.0);

      // Re-open WorkScheduleScreen, tap Clear All, and Save
      await tester.tap(find.text('Edit Workdays & Hours'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Work Schedule'));
      await tester.pumpAndSettle();

      final savedCleared = await repo.getWorkSchedule();
      expect(savedCleared.isEmpty, isTrue);
      expect(savedCleared.effectiveWorkDays, isEmpty);
    });
  });
}
