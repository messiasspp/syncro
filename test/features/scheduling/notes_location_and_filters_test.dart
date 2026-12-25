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
import 'package:syncro/features/scheduling/domain/services/backup_service.dart';
import 'package:syncro/features/scheduling/domain/services/calendar_sync_service.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/features/scheduling/presentation/screens/agenda_screen.dart';
import 'package:syncro/features/scheduling/presentation/screens/entities_screen.dart';
import 'package:syncro/features/scheduling/presentation/screens/scheduler_screen.dart';
import 'package:syncro/features/scheduling/presentation/widgets/appointment_detail_sheet.dart';
import 'package:syncro/features/scheduling/presentation/widgets/quick_create_event_sheet.dart';

void main() {
  group('Appointment Location & Notes persistence and sync', () {
    test('BackupService JSON round-trip and ICS export/import preserve location & notes', () async {
      final repo = InMemorySchedulingRepository();
      const group = EventType(
        id: 'et_1',
        name: 'Clinical Trial',
        code: 'CT',
        minDuration: Duration(minutes: 60),
        maxDuration: Duration(minutes: 60),
      );
      const person = Entity(
        id: 'ent_1',
        name: 'Ana Silva',
        phone: '+5511999990000',
        defaultEventTypeId: 'et_1',
      );
      final apt = Appointment(
        id: 'apt_1',
        entityId: 'ent_1',
        eventTypeId: 'et_1',
        timeRange: TimeRange(
          start: DateTime(2026, 12, 10, 14, 0),
          end: DateTime(2026, 12, 10, 15, 0),
        ),
        status: AppointmentStatus.confirmed,
        location: 'Room 204, Clinic North',
        notes: 'Bring fasting lab results',
      );

      await repo.upsertEventType(group);
      await repo.upsertEntity(person);
      await repo.upsertAppointment(apt);

      const backup = BackupService();
      final jsonStr = await backup.exportBackupJson(repo);
      final restoredRepo = InMemorySchedulingRepository();
      final summary = await backup.importBackupJson(restoredRepo, jsonStr);

      expect(summary.appointmentsCount, equals(1));
      final restoredApts = await restoredRepo.getAllAppointments();
      expect(restoredApts.single.location, equals('Room 204, Clinic North'));
      expect(restoredApts.single.notes, equals('Bring fasting lab results'));

      final ics = await backup.exportIcs(repo);
      expect(ics, contains(r'LOCATION:Room 204\, Clinic North'));
      expect(ics, contains('Notes: Bring fasting lab results'));

      final icsRepo = InMemorySchedulingRepository();
      final importedIcs = await backup.importIcs(
        icsRepo,
        ics,
        defaultEventTypeId: 'et_1',
        defaultEntityId: 'ent_1',
      );
      expect(importedIcs.single.location, equals('Room 204, Clinic North'));
    });

    test('CalendarSyncService writes location & notes into ExternalCalendarEvent', () async {
      final repo = InMemorySchedulingRepository();
      final client = InMemoryCalendarClient();
      const group = EventType(
        id: 'et_1',
        name: 'Consult',
        code: 'CON',
        minDuration: Duration(minutes: 45),
        maxDuration: Duration(minutes: 45),
      );
      const person = Entity(
        id: 'ent_1',
        name: 'Bruno Costa',
        defaultEventTypeId: 'et_1',
      );
      final range = TimeRange(
        start: DateTime(2026, 12, 11, 9, 0),
        end: DateTime(2026, 12, 11, 9, 45),
      );
      final apt = Appointment(
        id: 'apt_sync_1',
        entityId: 'ent_1',
        eventTypeId: 'et_1',
        timeRange: range,
        status: AppointmentStatus.confirmed,
        location: 'Av. Paulista 1000',
        notes: 'First evaluation',
      );

      await repo.upsertEventType(group);
      await repo.upsertEntity(person);
      await repo.upsertAppointment(apt);

      final syncService = CalendarSyncService(
        repository: repo,
        calendarClient: client,
      );
      final synced = await syncService.pushAppointmentToCalendar(apt);
      final updatedEt = await repo.getEventTypeById('et_1');
      final events = await client.retrieveEvents(
        calendarId: updatedEt!.calendarMappingId!,
        range: TimeRange(
          start: DateTime(2026, 12, 11, 0, 0),
          end: DateTime(2026, 12, 12, 0, 0),
        ),
      );

      expect(synced.externalCalendarEventId, isNotNull);
      expect(events, hasLength(1));
      expect(events.single.location, equals('Av. Paulista 1000'));
      expect(events.single.description, contains('Notes: First evaluation'));
    });

    test('AppStrings.buildConfirmationMessage includes location and supports placeholders', () {
      final range = TimeRange(
        start: DateTime(2026, 12, 10, 14, 0),
        end: DateTime(2026, 12, 10, 15, 0),
      );
      const enStrings = AppStrings(language: AppLanguage.en, use24Hour: true);
      const ptStrings = AppStrings(language: AppLanguage.ptBr, use24Hour: true);

      final enMsg = enStrings.buildConfirmationMessage(
        participantName: 'Ana',
        eventTypeName: 'Consult',
        timeRange: range,
        location: 'Room 204',
      );
      expect(enMsg, contains('Location: Room 204'));

      final ptMsg = ptStrings.buildConfirmationMessage(
        participantName: 'Ana',
        eventTypeName: 'Consulta',
        timeRange: range,
        location: 'Sala 3',
        tone: MessageTone.reminder,
      );
      expect(ptMsg, contains('Local: Sala 3'));

      final customMsg = enStrings.buildConfirmationMessage(
        participantName: 'Ana',
        eventTypeName: 'Consult',
        timeRange: range,
        location: 'Google Meet',
        notes: 'Fasting 8h',
        tone: MessageTone.custom,
        customTemplate: '{name} @ {location} ({notes})',
      );
      expect(customMsg, equals('Ana @ Google Meet (Fasting 8h)'));
    });
  });

  group('UI flows for Location & Notes, 1-Tap Contact, and Search Filters', () {
    testWidgets(
      'QuickCreateEventSheet saves Location & Notes and AppointmentDetailSheet edits them + shows 1-tap contact buttons',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = InMemorySchedulingRepository();
        final client = InMemoryCalendarClient();
        await repo.upsertEventType(
          const EventType(
            id: 'et_1',
            name: 'Therapy',
            code: 'THE',
            minDuration: Duration(minutes: 60),
            maxDuration: Duration(minutes: 60),
          ),
        );
        await repo.upsertEntity(
          const Entity(
            id: 'ent_1',
            name: 'Ana Silva',
            phone: '+5511999990000',
            email: 'ana@example.com',
            defaultEventTypeId: 'et_1',
          ),
        );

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
                  builder: (ctx) => Column(
                    children: [
                      ElevatedButton(
                        onPressed: () => QuickCreateEventSheet.show(
                          ctx,
                          onOpenSmartScheduler: () {},
                        ),
                        child: const Text('Open Quick Create'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Open Quick Create'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.widgetWithText(TextField, 'Location (optional)'),
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Location (optional)'),
          'Room 12',
        );
        await tester.ensureVisible(
          find.widgetWithText(TextField, 'Notes (optional)'),
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Notes (optional)'),
          'Bring exam',
        );

        final saveBtn = find.text('Save & Sync');
        await tester.ensureVisible(saveBtn);
        await tester.pumpAndSettle();
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final apts = await repo.getAllAppointments();
        expect(apts, hasLength(1));
        expect(apts.single.location, equals('Room 12'));
        expect(apts.single.notes, equals('Bring exam'));

        // Now open AppointmentDetailSheet for that appointment
        final group = await repo.getEventTypeById('et_1');
        final person = await repo.getEntityById('ent_1');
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
                      appointment: apts.single,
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

        // 1-Tap contact buttons are rendered directly on detail sheet
        final detailScrollable = find
            .descendant(
              of: find.byType(AppointmentDetailSheet),
              matching: find.byType(Scrollable),
            )
            .first;
        final waBtn = find.text('WhatsApp');
        await tester.scrollUntilVisible(
          waBtn,
          200,
          scrollable: detailScrollable,
        );
        await tester.pumpAndSettle();
        expect(waBtn, findsOneWidget);
        expect(find.text('SMS'), findsOneWidget);
        expect(find.text('Call'), findsOneWidget);
        expect(find.text('Email'), findsOneWidget);
        expect(find.text('Templates / Copy'), findsOneWidget);
        expect(find.byIcon(Icons.map_outlined), findsOneWidget);

        // Update Location and Notes and save
        await tester.scrollUntilVisible(
          find.widgetWithText(TextField, 'Location'),
          -200,
          scrollable: detailScrollable,
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Location'),
          'Room 305',
        );
        await tester.ensureVisible(find.widgetWithText(TextField, 'Notes'));
        await tester.enterText(
          find.widgetWithText(TextField, 'Notes'),
          'Confirmed by phone',
        );
        final saveChanges = find.text('Save Changes');
        await tester.scrollUntilVisible(
          saveChanges,
          200,
          scrollable: detailScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(saveChanges);
        await tester.pumpAndSettle();

        final updatedApts = await repo.getAllAppointments();
        expect(updatedApts.single.location, equals('Room 305'));
        expect(updatedApts.single.notes, equals('Confirmed by phone'));
      },
    );

    testWidgets(
      'AgendaScreen renders Location & Notes and filters by Location, Notes, and clears filters',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = InMemorySchedulingRepository();
        await repo.upsertEventType(
          const EventType(
            id: 'et_1',
            name: 'Clinic',
            code: 'CL',
            minDuration: Duration(minutes: 60),
            maxDuration: Duration(minutes: 60),
          ),
        );
        await repo.upsertEntity(
          const Entity(id: 'ent_1', name: 'Ana Silva', defaultEventTypeId: 'et_1'),
        );
        await repo.upsertEntity(
          const Entity(id: 'ent_2', name: 'Bruno Costa', defaultEventTypeId: 'et_1'),
        );
        await repo.upsertAppointment(
          Appointment(
            id: 'apt_a',
            entityId: 'ent_1',
            eventTypeId: 'et_1',
            timeRange: TimeRange(
              start: DateTime(2026, 10, 20, 10, 0),
              end: DateTime(2026, 10, 20, 11, 0),
            ),
            status: AppointmentStatus.confirmed,
            location: 'Paulista Lab',
            notes: 'Bring ID document',
          ),
        );
        await repo.upsertAppointment(
          Appointment(
            id: 'apt_b',
            entityId: 'ent_2',
            eventTypeId: 'et_1',
            timeRange: TimeRange(
              start: DateTime(2026, 10, 21, 14, 0),
              end: DateTime(2026, 10, 21, 15, 0),
            ),
            status: AppointmentStatus.confirmed,
            location: 'South Wing',
            notes: 'Follow-up check',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              schedulingRepositoryProvider.overrideWithValue(repo),
              calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
            ],
            child: MaterialApp(
              theme: SyncroTheme.darkTheme,
              home: const Scaffold(body: AgendaScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Paulista Lab'), findsOneWidget);
        expect(find.text('Bring ID document'), findsOneWidget);
        expect(find.text('South Wing'), findsOneWidget);

        // Search by location
        await tester.enterText(
          find.widgetWithText(TextField, 'Search event, person, location, or note...'),
          'Paulista',
        );
        await tester.pumpAndSettle();

        expect(find.text('Ana Silva'), findsOneWidget);
        expect(find.text('Bruno Costa'), findsNothing);
        expect(find.text('1 of 2 events'), findsOneWidget);
        expect(find.text('Clear filters'), findsOneWidget);

        // Clear filters brings Bruno back
        await tester.tap(find.text('Clear filters'));
        await tester.pumpAndSettle();
        expect(find.text('Bruno Costa'), findsOneWidget);
      },
    );

    testWidgets(
      'EntitiesScreen filters by Group chip and search text, and clears filters',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = InMemorySchedulingRepository();
        await repo.upsertEventType(
          const EventType(
            id: 'et_clinic',
            name: 'Clinic',
            code: 'CL',
            minDuration: Duration(minutes: 60),
            maxDuration: Duration(minutes: 60),
          ),
        );
        await repo.upsertEventType(
          const EventType(
            id: 'et_friends',
            name: 'Friends',
            code: 'FRI',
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
            defaultEventTypeId: 'et_friends',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              schedulingRepositoryProvider.overrideWithValue(repo),
              calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
            ],
            child: MaterialApp(
              theme: SyncroTheme.darkTheme,
              home: const Scaffold(body: EntitiesScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ana Silva'), findsOneWidget);
        expect(find.text('Bruno Costa'), findsOneWidget);
        expect(find.text('CL • Clinic (1)'), findsOneWidget);
        expect(find.text('FRI • Friends (1)'), findsOneWidget);

        // Tap group filter chip
        await tester.ensureVisible(find.text('FRI • Friends (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('FRI • Friends (1)'));
        await tester.pumpAndSettle();

        expect(find.text('Bruno Costa'), findsOneWidget);
        expect(find.text('Ana Silva'), findsNothing);
        expect(find.text('1 of 2 people'), findsOneWidget);

        // Clear restores all
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(find.text('Ana Silva'), findsOneWidget);
        expect(find.text('Bruno Costa'), findsOneWidget);
      },
    );

    testWidgets(
      'SchedulerScreen groups many candidate slots by Day and Turn and expands on tap to book',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = InMemorySchedulingRepository();
        final client = InMemoryCalendarClient(initialCalendars: const []);
        await repo.upsertEventType(
          const EventType(
            id: 'et_flex',
            name: 'Flexible Consult',
            code: 'FLX',
            workHoursConstraint: WorkHoursConstraint.bothFlexible,
            minDuration: Duration(minutes: 60),
            maxDuration: Duration(minutes: 60),
          ),
        );
        await repo.upsertEntity(
          const Entity(
            id: 'ent_1',
            name: 'Ana Silva',
            defaultEventTypeId: 'et_flex',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              schedulingRepositoryProvider.overrideWithValue(repo),
              calendarClientProvider.overrideWithValue(client),
            ],
            child: MaterialApp(
              theme: SyncroTheme.darkTheme,
              home: const Scaffold(body: SchedulerScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final findBtn = find.text('Find Collision-Free Slots');
        await tester.ensureVisible(findBtn);
        await tester.pumpAndSettle();
        await tester.tap(findBtn);
        await tester.pumpAndSettle();

        // Grouped header visible and slots collapsed initially (no Book Slot buttons yet)
        expect(
          find.textContaining('available slots across'),
          findsOneWidget,
        );
        expect(find.text('Book Slot'), findsNothing);
        expect(find.text('Morning'), findsNothing);

        // Tap first Day card (via calendar icon inside day header)
        final firstDayIcon = find.byIcon(Icons.calendar_today_rounded).first;
        await tester.ensureVisible(firstDayIcon);
        await tester.pumpAndSettle();
        await tester.tap(firstDayIcon);
        await tester.pumpAndSettle();

        // Turn headers appear inside the expanded day, slots still collapsed
        expect(find.text('Morning'), findsWidgets);
        expect(find.text('Afternoon'), findsWidgets);
        expect(find.text('Night'), findsWidgets);
        expect(find.text('Book Slot'), findsNothing);

        // Tap Morning turn header to reveal slots
        await tester.ensureVisible(find.text('Morning').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Morning').first);
        await tester.pumpAndSettle();

        expect(find.text('Book Slot'), findsWidgets);

        // Book the first Morning slot
        final firstBook = find.text('Book Slot').first;
        await tester.ensureVisible(firstBook);
        await tester.pumpAndSettle();
        await tester.tap(firstBook);
        await tester.pumpAndSettle();

        final apts = await repo.getAllAppointments();
        expect(apts, hasLength(1));
        expect(apts.single.entityId, equals('ent_1'));
      },
    );
  });
}
