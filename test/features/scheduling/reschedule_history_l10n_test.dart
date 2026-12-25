import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncro/core/l10n/app_strings.dart';
import 'package:syncro/core/theme/syncro_theme.dart';
import 'package:syncro/features/scheduling/data/calendar/calendar_client.dart';
import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/domain/models/appointment.dart';
import 'package:syncro/features/scheduling/domain/models/entity.dart';
import 'package:syncro/features/scheduling/domain/models/event_type.dart';
import 'package:syncro/features/scheduling/domain/models/time_range.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/features/scheduling/presentation/screens/entities_screen.dart';
import 'package:syncro/features/scheduling/presentation/widgets/appointment_detail_sheet.dart';
import 'package:syncro/features/scheduling/presentation/widgets/slot_group_accordion.dart';
import 'package:syncro/main.dart';

void main() {
  test('AppStrings localizes short months, headers, and short dates in PT-BR & EN', () {
    const pt = AppStrings(language: AppLanguage.ptBr, use24Hour: true);
    const en = AppStrings(language: AppLanguage.en, use24Hour: true);
    final dt = DateTime(2026, 12, 8); // Tuesday

    expect(pt.monthName(2, short: true), equals('Fev'));
    expect(pt.monthName(5, short: true), equals('Mai'));
    expect(pt.monthName(12, short: true), equals('Dez'));
    expect(pt.formatDateHeader(dt), equals('Terça-feira, 8 de dez, 2026'));
    expect(pt.formatShortDate(dt), equals('08/12/2026 (Ter)'));

    expect(en.monthName(12, short: true), equals('Dec'));
    expect(en.formatDateHeader(dt), equals('Tuesday, Dec 8, 2026'));
    expect(en.formatShortDate(dt), equals('Tue, Dec 8, 2026'));
  });

  testWidgets(
    'AppointmentDetailSheet Find Next Free Slot picks grouped Day -> Turn -> Slot and saves',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final client = InMemoryCalendarClient(initialCalendars: const []);
      const group = EventType(
        id: 'et_flex',
        name: 'Consult',
        code: 'CON',
        workHoursConstraint: WorkHoursConstraint.bothFlexible,
        minDuration: Duration(minutes: 60),
        maxDuration: Duration(minutes: 60),
      );
      const person = Entity(
        id: 'ent_1',
        name: 'Ana Silva',
        defaultEventTypeId: 'et_flex',
      );
      final now = DateTime.now();
      final originalStart = DateTime(now.year, now.month, now.day + 1, 9, 0);
      final apt = Appointment(
        id: 'apt_resched',
        entityId: 'ent_1',
        eventTypeId: 'et_flex',
        timeRange: TimeRange(
          start: originalStart,
          end: originalStart.add(const Duration(hours: 1)),
        ),
        status: AppointmentStatus.confirmed,
      );
      await repo.upsertEventType(group);
      await repo.upsertEntity(person);
      await repo.upsertAppointment(apt);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => AppointmentDetailSheet.show(
                    ctx,
                    appointment: apt,
                    entity: person,
                    eventType: group,
                    strings: const AppStrings(
                      language: AppLanguage.en,
                      use24Hour: true,
                    ),
                  ),
                  child: const Text('Open Detail'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Detail'));
      await tester.pumpAndSettle();

      final findFreeBtn = find.text('Find Next Free Slot');
      await tester.ensureVisible(findFreeBtn);
      await tester.pumpAndSettle();
      await tester.tap(findFreeBtn);
      await tester.pumpAndSettle();

      // Picker sheet opened
      expect(find.byType(FreeSlotPickerSheet), findsOneWidget);
      expect(find.text('Pick'), findsNothing);

      // Expand a day and Afternoon turn
      final firstDayIcon = find.byIcon(Icons.calendar_today_rounded).first;
      await tester.ensureVisible(firstDayIcon);
      await tester.pumpAndSettle();
      await tester.tap(firstDayIcon);
      await tester.pumpAndSettle();

      final afternoonBtn = find.text('Afternoon').first;
      await tester.ensureVisible(afternoonBtn);
      await tester.pumpAndSettle();
      await tester.tap(afternoonBtn);
      await tester.pumpAndSettle();

      final pickBtn = find.text('Pick').first;
      await tester.ensureVisible(pickBtn);
      await tester.pumpAndSettle();
      await tester.tap(pickBtn);
      await tester.pumpAndSettle();

      // Back in detail sheet; save changes
      expect(find.byType(FreeSlotPickerSheet), findsNothing);
      final saveChangesBtn = find.text('Save Changes');
      await tester.scrollUntilVisible(
        saveChangesBtn,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(saveChangesBtn);
      await tester.pumpAndSettle();

      final updated = (await repo.getAllAppointments()).single;
      expect(updated.timeRange.start.hour, greaterThanOrEqualTo(12));
    },
  );

  testWidgets(
    'EntitiesScreen expands appointment history and Quick Schedule preselects person in SchedulerScreen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final client = InMemoryCalendarClient(initialCalendars: const []);
      await repo.upsertEventType(
        const EventType(
          id: 'et_clinic',
          name: 'Clinic',
          code: 'CL',
          minDuration: Duration(minutes: 60),
          maxDuration: Duration(minutes: 60),
        ),
      );
      await repo.upsertEntity(
        const Entity(
          id: 'ent_1',
          name: 'Ana Silva',
          defaultEventTypeId: 'et_clinic',
        ),
      );
      await repo.upsertEntity(
        const Entity(
          id: 'ent_2',
          name: 'Bruno Costa',
          defaultEventTypeId: 'et_clinic',
        ),
      );

      final now = DateTime.now();
      await repo.upsertAppointment(
        Appointment(
          id: 'apt_past',
          entityId: 'ent_2',
          eventTypeId: 'et_clinic',
          timeRange: TimeRange(
            start: now.subtract(const Duration(days: 5, hours: 2)),
            end: now.subtract(const Duration(days: 5, hours: 1)),
          ),
          status: AppointmentStatus.completed,
          location: 'Room 101',
        ),
      );
      await repo.upsertAppointment(
        Appointment(
          id: 'apt_future',
          entityId: 'ent_2',
          eventTypeId: 'et_clinic',
          timeRange: TimeRange(
            start: now.add(const Duration(days: 3, hours: 1)),
            end: now.add(const Duration(days: 3, hours: 2)),
          ),
          status: AppointmentStatus.confirmed,
          location: 'Room 202',
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to People tab (Tab 2 -> icon Icons.people_outline_rounded)
      await tester.tap(find.byIcon(Icons.people_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(EntitiesScreen), findsOneWidget);

      // Expand Bruno Costa's History
      final historyBtn = find.text('History');
      await tester.scrollUntilVisible(
        historyBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(historyBtn);
      await tester.pumpAndSettle();

      expect(find.text('Upcoming (1)'), findsOneWidget);
      expect(find.text('Past / Completed (1)'), findsOneWidget);
      expect(find.text('Room 202'), findsOneWidget);
      expect(find.text('Room 101'), findsOneWidget);

      // Tapping an appointment row opens AppointmentDetailSheet
      await tester.tap(find.text('Room 202'));
      await tester.pumpAndSettle();
      expect(find.byType(AppointmentDetailSheet), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      // Tap Bruno Costa's Schedule button (second card -> last Schedule button)
      final scheduleBtn = find.text('Schedule').last;
      await tester.ensureVisible(scheduleBtn);
      await tester.pumpAndSettle();
      await tester.tap(scheduleBtn);
      await tester.pumpAndSettle();

      // Verify Scheduler tab opened with Bruno Costa preselected
      expect(find.byType(EntitiesScreen), findsNothing);
      expect(find.text('Bruno Costa'), findsOneWidget);
    },
  );
}
