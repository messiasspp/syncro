import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncro/core/services/backup_file_service.dart';
import 'package:syncro/core/theme/syncro_theme.dart';
import 'package:syncro/features/scheduling/data/calendar/calendar_client.dart';
import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/domain/models/appointment.dart';
import 'package:syncro/features/scheduling/domain/models/entity.dart';
import 'package:syncro/features/scheduling/domain/models/event_type.dart';
import 'package:syncro/features/scheduling/domain/models/time_range.dart';
import 'package:syncro/features/scheduling/domain/services/backup_service.dart';
import 'package:syncro/features/scheduling/presentation/providers/preferences_persistence.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/features/scheduling/presentation/screens/settings_screen.dart';

class _FakeBackupFileService extends BackupFileService {
  PickedBackupFile? nextPickedFile;
  bool shareReturnValue = true;
  String? lastSavedFilename;
  String? lastSavedMimeType;
  String? lastSavedContent;
  String? lastSharedFilename;

  @override
  Future<SavedBackupFile?> saveDocument({
    required String filename,
    required String mimeType,
    required String content,
    required BackupService fallbackBackupService,
  }) async {
    lastSavedFilename = filename;
    lastSavedMimeType = mimeType;
    lastSavedContent = content;
    return SavedBackupFile(displayName: filename);
  }

  @override
  Future<PickedBackupFile?> openDocument() async => nextPickedFile;

  @override
  Future<bool> shareDocument({
    required String filename,
    required String mimeType,
    required String content,
    required String subject,
  }) async {
    lastSharedFilename = filename;
    return shareReturnValue;
  }
}

void main() {
  test('BackupService preserves app_preferences alongside data and supports legacy v1 JSON', () async {
    final repo = InMemorySchedulingRepository();
    await repo.setPreference(AppPreferenceKeys.appLanguage, 'ptBr');
    await repo.setPreference(AppPreferenceKeys.themeMode, 'light');
    await repo.setPreference(AppPreferenceKeys.reminderLeadMinutes, '15');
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
    await repo.upsertAppointment(
      Appointment(
        id: 'apt_1',
        entityId: 'ent_1',
        eventTypeId: 'et_1',
        timeRange: TimeRange(
          start: DateTime(2026, 12, 18, 10, 0),
          end: DateTime(2026, 12, 18, 11, 0),
        ),
        status: AppointmentStatus.confirmed,
        location: 'Room 12',
        notes: 'Fasting',
      ),
    );

    const backup = BackupService();
    final jsonStr = await backup.exportBackupJson(repo);

    final restoredRepo = InMemorySchedulingRepository();
    final summary = await backup.importBackupJson(restoredRepo, jsonStr);

    expect(summary.preferencesCount, equals(3));
    expect(summary.appointmentsCount, equals(1));
    final prefs = await restoredRepo.getAllPreferences();
    expect(prefs[AppPreferenceKeys.appLanguage], equals('ptBr'));
    expect(prefs[AppPreferenceKeys.themeMode], equals('light'));
    expect(prefs[AppPreferenceKeys.reminderLeadMinutes], equals('15'));

    // Legacy v1 JSON without 'preferences' key still restores cleanly.
    const legacyJson = '''
    {
      "version": 1,
      "eventTypes": [
        {
          "id": "et_old",
          "name": "Legacy",
          "minDurationMinutes": 30,
          "maxDurationMinutes": 30
        }
      ],
      "entities": [],
      "appointments": []
    }
    ''';
    final legacySummary = await backup.importBackupJson(restoredRepo, legacyJson);
    expect(legacySummary.eventTypesCount, equals(1));
    expect(legacySummary.preferencesCount, equals(0));
  });

  testWidgets(
    'SettingsScreen Save File, Share, Choose JSON File restore, and Choose ICS File import work cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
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
        const Entity(id: 'ent_1', name: 'Ana Silva', defaultEventTypeId: 'et_1'),
      );
      await repo.upsertAppointment(
        Appointment(
          id: 'apt_1',
          entityId: 'ent_1',
          eventTypeId: 'et_1',
          timeRange: TimeRange(
            start: DateTime(2026, 12, 19, 15, 0),
            end: DateTime(2026, 12, 19, 16, 0),
          ),
          status: AppointmentStatus.confirmed,
        ),
      );

      final fakeFileSvc = _FakeBackupFileService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(
              InMemoryCalendarClient(initialCalendars: const []),
            ),
            backupFileServiceProvider.overrideWithValue(fakeFileSvc),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: const Scaffold(body: SettingsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll to Backup & Restore Export button
      final exportBtn = find.text('Export');
      await tester.scrollUntilVisible(
        exportBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(exportBtn);
      await tester.pumpAndSettle();
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();

      expect(find.text('Save File'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);

      await tester.ensureVisible(find.text('Save File'));
      await tester.tap(find.text('Save File'));
      await tester.pumpAndSettle();

      expect(fakeFileSvc.lastSavedMimeType, equals('application/json'));
      expect(fakeFileSvc.lastSavedFilename, endsWith('.json'));
      expect(fakeFileSvc.lastSavedContent, isNotNull);
      expect(
        find.textContaining('Saved: ${fakeFileSvc.lastSavedFilename}'),
        findsOneWidget,
      );

      // Re-open Export and test Share button
      await tester.ensureVisible(exportBtn);
      await tester.pumpAndSettle();
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Share'));
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(fakeFileSvc.lastSharedFilename, endsWith('.json'));

      // Clear repo and restore from fake picked JSON file
      final savedJson = fakeFileSvc.lastSavedContent!;
      await repo.clearAllData();
      expect(await repo.getAllEntities(), isEmpty);

      fakeFileSvc.nextPickedFile = PickedBackupFile(
        content: savedJson,
        displayName: 'my_syncro_backup.json',
      );

      final restoreBtn = find.text('Restore');
      await tester.scrollUntilVisible(
        restoreBtn,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(restoreBtn);
      await tester.pumpAndSettle();
      await tester.tap(restoreBtn);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Choose File (.json / .ics)'));
      await tester.tap(find.text('Choose File (.json / .ics)'));
      await tester.pumpAndSettle();
      expect(find.text('my_syncro_backup.json'), findsOneWidget);

      // Tap dialog Restore button
      await tester.ensureVisible(find.text('Restore').last);
      await tester.tap(find.text('Restore').last);
      await tester.pumpAndSettle();

      final restoredEntities = await repo.getAllEntities();
      expect(restoredEntities.map((e) => e.name), contains('Ana Silva'));
      expect(await repo.getAllAppointments(), hasLength(1));

      // Clear repo again and import a raw .ics file on an empty DB
      await repo.clearAllData();
      fakeFileSvc.nextPickedFile = const PickedBackupFile(
        displayName: 'clinic_events.ics',
        content: '''
BEGIN:VCALENDAR
VERSION:2.0
BEGIN:VEVENT
UID:evt_ics_1@syncro.app
DTSTART:20261220T130000Z
DTEND:20261220T140000Z
SUMMARY:Imported Visit
LOCATION:Room 9
STATUS:CONFIRMED
END:VEVENT
END:VCALENDAR
''',
      );

      await tester.ensureVisible(find.text('Restore').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Restore').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Choose File (.json / .ics)'));
      await tester.tap(find.text('Choose File (.json / .ics)'));
      await tester.pumpAndSettle();
      expect(find.text('clinic_events.ics'), findsOneWidget);

      await tester.ensureVisible(find.text('Restore').last);
      await tester.tap(find.text('Restore').last);
      await tester.pumpAndSettle();

      final importedApts = await repo.getAllAppointments();
      expect(importedApts, hasLength(1));
      expect(importedApts.single.location, equals('Room 9'));
    },
  );
}
