import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncro/core/l10n/app_strings.dart';
import 'package:syncro/core/theme/syncro_theme.dart';
import 'package:syncro/features/scheduling/data/calendar/calendar_client.dart';
import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/domain/models/appointment.dart';
import 'package:syncro/features/scheduling/domain/models/conflict_report.dart';
import 'package:syncro/features/scheduling/domain/models/entity.dart';
import 'package:syncro/features/scheduling/domain/models/event_type.dart';
import 'package:syncro/features/scheduling/domain/models/external_calendar.dart';
import 'package:syncro/features/scheduling/domain/models/time_range.dart';
import 'package:syncro/features/scheduling/presentation/providers/preferences_persistence.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/features/scheduling/presentation/widgets/calendar_connect_sheet.dart';
import 'package:syncro/features/scheduling/presentation/widgets/conflict_resolution_sheet.dart';
import 'package:syncro/main.dart';

void main() {
  group('Preferences persistence', () {
    test('InMemorySchedulingRepository CRUD and clearAllData preserves prefs',
        () async {
      final repo = InMemorySchedulingRepository();

      expect(await repo.getAllPreferences(), isEmpty);

      await repo.setPreference(AppPreferenceKeys.themeMode, 'light');
      await repo.setPreference(AppPreferenceKeys.appLanguage, 'ptBr');
      expect(await repo.getAllPreferences(), {
        AppPreferenceKeys.themeMode: 'light',
        AppPreferenceKeys.appLanguage: 'ptBr',
      });

      await repo.setPreference(AppPreferenceKeys.themeMode, null);
      expect(await repo.getAllPreferences(), {
        AppPreferenceKeys.appLanguage: 'ptBr',
      });

      await repo.clearAllData();
      expect(await repo.getAllPreferences(), {
        AppPreferenceKeys.appLanguage: 'ptBr',
      });
    });

    testWidgets(
        'persists all preferences across fresh ProviderScope restarts',
        (WidgetTester tester) async {
      final sharedRepo = InMemorySchedulingRepository();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('session_1'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(sharedRepo),
            calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container1 = ProviderScope.containerOf(
        tester.element(find.byType(SyncroHomeScreen)),
      );
      container1.read(themeModeProvider.notifier).state = ThemeMode.light;
      container1.read(appLanguageProvider.notifier).state = AppLanguage.ptBr;
      container1.read(use24HourFormatProvider.notifier).state = false;
      container1.read(reminderLeadMinutesProvider.notifier).state = 60;
      container1.read(activeMessageToneProvider.notifier).state =
          MessageTone.clinical;
      container1.read(customMessageTemplateProvider.notifier).state =
          'Oi {name}, confirmado {date}';
      container1.read(showExternalEventsInAgendaProvider.notifier).state =
          true;
      container1.read(selectedPrimaryCalendarIdProvider.notifier).state =
          'cal-custom-1';

      await tester.pumpAndSettle();

      // Unmount first ProviderScope completely so a brand-new session starts.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('session_2'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(sharedRepo),
            calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container2 = ProviderScope.containerOf(
        tester.element(find.byType(SyncroHomeScreen)),
      );
      await container2.read(preferencesHydrationProvider.future);

      expect(container2.read(themeModeProvider), ThemeMode.light);
      expect(container2.read(appLanguageProvider), AppLanguage.ptBr);
      expect(container2.read(use24HourFormatProvider), isFalse);
      expect(container2.read(reminderLeadMinutesProvider), 60);
      expect(container2.read(activeMessageToneProvider), MessageTone.clinical);
      expect(
        container2.read(customMessageTemplateProvider),
        'Oi {name}, confirmado {date}',
      );
      expect(container2.read(showExternalEventsInAgendaProvider), isTrue);
      expect(
        container2.read(selectedPrimaryCalendarIdProvider),
        'cal-custom-1',
      );
    });

    testWidgets(
        'auto-detects pt_BR locale on first launch and respects saved en preference',
        (WidgetTester tester) async {
      tester.platformDispatcher.localeTestValue = const Locale('pt', 'BR');
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);

      final repo = InMemorySchedulingRepository();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('first_launch_pt'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container1 = ProviderScope.containerOf(
        tester.element(find.byType(SyncroHomeScreen)),
      );
      expect(container1.read(appLanguageProvider), AppLanguage.ptBr);

      // Explicitly save English and verify it wins over pt_BR system locale.
      await repo.setPreference(AppPreferenceKeys.appLanguage, 'en');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('second_launch_en'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      final container2 = ProviderScope.containerOf(
        tester.element(find.byType(SyncroHomeScreen)),
      );
      expect(container2.read(appLanguageProvider), AppLanguage.en);
    });
  });

  group('Live sync status badge', () {
    testWidgets('reflects local, cloud, syncing, error, conflicts, and offline',
        (WidgetTester tester) async {
      final repo = InMemorySchedulingRepository();
      final client = InMemoryCalendarClient();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('badge_connected'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Default InMemoryCalendarClient provides local/device calendars without Google Cloud email.
      expect(find.text('Local'), findsOneWidget);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SyncroHomeScreen)),
      );

      // Cloud connected -> Synced
      container.read(googleCloudConnectedEmailProvider.notifier).state =
          'doctor@gmail.com';
      await tester.pump();
      expect(find.text('Synced'), findsOneWidget);

      // Error state -> Offline
      container.read(calendarLastSyncErrorProvider.notifier).state =
          'Network timeout';
      await tester.pump();
      expect(find.text('Offline'), findsOneWidget);

      // Syncing in progress -> Syncing (takes precedence)
      container.read(calendarSyncInProgressProvider.notifier).state = true;
      await tester.pump();
      expect(find.text('Syncing'), findsOneWidget);

      // Conflicts -> conflict count badge
      container.read(calendarSyncInProgressProvider.notifier).state = false;
      container.read(calendarLastSyncErrorProvider.notifier).state = null;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      final conflictRange = TimeRange(
        start: DateTime(2026, 12, 10, 10),
        end: DateTime(2026, 12, 10, 11),
      );
      final fakeConflict = ConflictReport(
        appointment: Appointment(
          id: 'apt-1',
          entityId: 'ent-1',
          eventTypeId: 'et-1',
          timeRange: conflictRange,
        ),
        conflictingEvent: ExternalCalendarEvent(
          calendarId: 'cal-1',
          externalEventId: 'ext-1',
          title: 'Busy',
          timeRange: conflictRange,
        ),
        calendarName: 'Personal',
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('badge_conflicts'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
            calendarConflictsProvider.overrideWith(
              (ref) async => {'apt-1': fakeConflict},
            ),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 conflict'), findsOneWidget);

      // Tapping the conflict badge opens ConflictResolutionSheet directly
      await tester.tap(find.text('1 conflict'));
      await tester.pumpAndSettle();
      expect(find.byType(ConflictResolutionSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(ConflictResolutionSheet))).pop();
      await tester.pumpAndSettle();

      // Disconnected (no calendars at all) -> Connect
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('badge_disconnected'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(
              InMemoryCalendarClient(initialCalendars: const []),
            ),
            calendarConflictsProvider.overrideWith((ref) async => const {}),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Connect'), findsOneWidget);
    });

    testWidgets(
        'does not spin endlessly while externalCalendarsFutureProvider is loading',
        (WidgetTester tester) async {
      final repo = InMemorySchedulingRepository();
      final pendingCompleter = Completer<List<ExternalCalendar>>();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('badge_loading_calendars_disconnected'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(
              InMemoryCalendarClient(initialCalendars: const []),
            ),
            externalCalendarsFutureProvider.overrideWith(
              (ref) => pendingCompleter.future,
            ),
            calendarConflictsProvider.overrideWith((ref) async => const {}),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Syncing'), findsNothing);
      expect(find.text('Connect'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('badge_loading_calendars_cloud'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(
              InMemoryCalendarClient(initialCalendars: const []),
            ),
            externalCalendarsFutureProvider.overrideWith(
              (ref) => pendingCompleter.future,
            ),
            calendarConflictsProvider.overrideWith((ref) async => const {}),
            googleCloudConnectedEmailProvider.overrideWith(
              (ref) => 'doctor@gmail.com',
            ),
          ],
          child: const SyncroApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Syncing'), findsNothing);
      expect(find.text('Synced'), findsOneWidget);
    });
  });

  group('Agenda Home top stat card filters', () {
    testWidgets(
        'tapping Total, Confirmed, and Suggested cards filters displayed appointments',
        (WidgetTester tester) async {
      final repo = InMemorySchedulingRepository();
      await repo.upsertEventType(
        const EventType(
          id: 'et-filter',
          name: 'Consultation',
          colorHex: '#6366F1',
          minDuration: Duration(minutes: 30),
          maxDuration: Duration(minutes: 60),
        ),
      );
      await repo.upsertEntity(
        const Entity(
          id: 'ent-confirmed',
          name: 'Alice Confirmed',
          defaultEventTypeId: 'et-filter',
        ),
      );
      await repo.upsertEntity(
        const Entity(
          id: 'ent-suggested',
          name: 'Bob Suggested',
          defaultEventTypeId: 'et-filter',
        ),
      );
      await repo.upsertAppointment(
        Appointment(
          id: 'apt-confirmed',
          entityId: 'ent-confirmed',
          eventTypeId: 'et-filter',
          timeRange: TimeRange(
            start: DateTime(2026, 10, 19, 9, 0),
            end: DateTime(2026, 10, 19, 10, 0),
          ),
          status: AppointmentStatus.confirmed,
        ),
      );
      await repo.upsertAppointment(
        Appointment(
          id: 'apt-suggested',
          entityId: 'ent-suggested',
          eventTypeId: 'et-filter',
          timeRange: TimeRange(
            start: DateTime(2026, 10, 19, 11, 0),
            end: DateTime(2026, 10, 19, 12, 0),
          ),
          status: AppointmentStatus.suggested,
        ),
      );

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

      // Initially Total (all) is active -> both appointments visible
      expect(find.text('Alice Confirmed'), findsOneWidget);
      expect(find.text('Bob Suggested'), findsOneWidget);

      // Tap Confirmed card -> only Alice Confirmed visible
      await tester.tap(find.text('Confirmed').first);
      await tester.pumpAndSettle();
      expect(find.text('Alice Confirmed'), findsOneWidget);
      expect(find.text('Bob Suggested'), findsNothing);

      // Tap Suggested card -> only Bob Suggested visible
      await tester.tap(find.text('Suggested').first);
      await tester.pumpAndSettle();
      expect(find.text('Alice Confirmed'), findsNothing);
      expect(find.text('Bob Suggested'), findsOneWidget);

      // Tap Total card -> both visible again
      await tester.tap(find.text('Total').first);
      await tester.pumpAndSettle();
      expect(find.text('Alice Confirmed'), findsOneWidget);
      expect(find.text('Bob Suggested'), findsOneWidget);
    });
  });

  group('Streamlined CalendarConnectSheet', () {
    testWidgets(
        'shows Google Sign-In when signed out and clean status when signed in without developer buttons',
        (WidgetTester tester) async {
      final repo = InMemorySchedulingRepository();
      final client = InMemoryCalendarClient();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('connect_sheet_signed_out'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CalendarConnectSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.text('Token / OAuth'), findsNothing);
      expect(find.text('Connect Google Cloud API'), findsNothing);
      expect(find.text('Ensure Default "Syncro" Calendar'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('connect_sheet_signed_in'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
            googleCloudConnectedEmailProvider.overrideWith(
              (ref) => 'doctor@gmail.com',
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CalendarConnectSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Google Calendar'), findsOneWidget);
      expect(find.text('doctor@gmail.com'), findsOneWidget);
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Ensure Default "Syncro" Calendar'), findsNothing);
      expect(find.text('Token / OAuth'), findsNothing);
    });

    testWidgets(
        'external calendar events default to off and require explicit confirmation to enable',
        (WidgetTester tester) async {
      final repo = InMemorySchedulingRepository();
      final client = InMemoryCalendarClient();

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('external_events_confirm_test'),
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(client),
          ],
          child: const MaterialApp(
            home: Scaffold(body: CalendarConnectSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CalendarConnectSheet)),
      );
      expect(container.read(showExternalEventsInAgendaProvider), isFalse);

      // Tap switch -> confirmation dialog appears
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Show Calendar Events in Syncro?'), findsOneWidget);

      // Cancel keeps switch off
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(container.read(showExternalEventsInAgendaProvider), isFalse);

      // Tap switch again and confirm -> turns on
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yes, Show'));
      await tester.pumpAndSettle();
      expect(container.read(showExternalEventsInAgendaProvider), isTrue);
    });
  });
}
