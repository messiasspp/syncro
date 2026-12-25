import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/calendar/calendar_client.dart';
import '../../data/calendar/device_calendar_client.dart';
import '../../data/calendar/google_cloud_calendar_service.dart';
import '../../data/local/app_database.dart';
import '../../data/repositories/drift_scheduling_repository.dart';
import '../../data/repositories/scheduling_repository.dart';
import '../../domain/models/appointment.dart';
import '../../domain/models/conflict_report.dart';
import '../../domain/models/entity.dart';
import '../../domain/models/event_type.dart';
import '../../domain/models/external_calendar.dart';
import '../../domain/models/protocol_enrollment.dart';
import '../../domain/models/time_range.dart';
import '../../domain/models/work_schedule.dart';
import '../../domain/services/backup_service.dart';
import '../../domain/services/calendar_sync_service.dart';
import '../../../../core/services/backup_file_service.dart';

/// Singleton Drift SQLite database provider.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() {
    db.close();
  });
  return db;
});

/// Core repository provider. Can be overridden in tests with [InMemorySchedulingRepository].
final schedulingRepositoryProvider = Provider<SchedulingRepository>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return DriftSchedulingRepository(db);
});

/// Google Calendar REST v3 & OAuth2 service provider.
final googleCloudCalendarServiceProvider =
    Provider<GoogleCloudCalendarService>((ref) {
  return GoogleCloudCalendarService();
});

/// Reactive email address for an active Google Cloud Calendar API session.
final googleCloudConnectedEmailProvider = StateProvider<String?>((ref) {
  return null;
});

/// Platform-aware CalendarClient provider (`device_calendar` on iOS/Android,
/// with transparent in-memory sandbox fallback on desktop/tests).
final calendarClientProvider = Provider<CalendarClient>((ref) {
  final cloudService = ref.watch(googleCloudCalendarServiceProvider);
  return NativeDeviceCalendarClient(cloudService: cloudService);
});

/// Two-way Calendar Synchronization & Busy-Slot Aggregation Service provider.
final calendarSyncServiceProvider = Provider<CalendarSyncService>((ref) {
  final repository = ref.watch(schedulingRepositoryProvider);
  final calendarClient = ref.watch(calendarClientProvider);
  final cloudService = ref.watch(googleCloudCalendarServiceProvider);
  return CalendarSyncService(
    repository: repository,
    calendarClient: calendarClient,
    cloudService: cloudService,
  );
});

/// Provides the list of accessible native/external calendars on the device
/// passively without re-triggering interactive permission dialogs.
final externalCalendarsFutureProvider =
    FutureProvider<List<ExternalCalendar>>((ref) async {
  final client = ref.watch(calendarClientProvider);
  final granted = await client.hasPermissions();
  if (!granted) return const [];
  return client.retrieveCalendars();
});

/// Ensures the local database is initialized on startup (clean-slate by default).
final databaseInitializerProvider = FutureProvider<bool>((ref) async {
  await ref.watch(schedulingRepositoryProvider).getWorkSchedule();
  return false;
});

/// Reactive stream of the user's configured [WorkSchedule].
final workScheduleStreamProvider = StreamProvider<WorkSchedule>((ref) async* {
  await ref.watch(databaseInitializerProvider.future);
  final repo = ref.watch(schedulingRepositoryProvider);
  yield* repo.watchWorkSchedule();
});

/// Reactive stream of all configured [EventType] categories.
final eventTypesStreamProvider = StreamProvider<List<EventType>>((ref) async* {
  await ref.watch(databaseInitializerProvider.future);
  final repo = ref.watch(schedulingRepositoryProvider);
  yield* repo.watchAllEventTypes();
});

/// Reactive stream of all participants ([Entity]: Friends & Clinical Patients).
final entitiesStreamProvider = StreamProvider<List<Entity>>((ref) async* {
  await ref.watch(databaseInitializerProvider.future);
  final repo = ref.watch(schedulingRepositoryProvider);
  yield* repo.watchAllEntities();
});

/// Reactive stream of all [ProtocolEnrollment] roadmaps.
final protocolEnrollmentsStreamProvider =
    StreamProvider<List<ProtocolEnrollment>>((ref) async* {
  await ref.watch(databaseInitializerProvider.future);
  final repo = ref.watch(schedulingRepositoryProvider);
  yield* repo.watchAllProtocolEnrollments();
});

/// Reactive stream of all scheduled and suggested [Appointment] items.
final appointmentsStreamProvider =
    StreamProvider<List<Appointment>>((ref) async* {
  await ref.watch(databaseInitializerProvider.future);
  final repo = ref.watch(schedulingRepositoryProvider);
  yield* repo.watchAllAppointments();
});

/// Provides real-time detected collisions between Syncro appointments and external calendar events.
final calendarConflictsProvider =
    FutureProvider<Map<String, ConflictReport>>((ref) async {
  ref.watch(appointmentsStreamProvider);
  final syncService = ref.watch(calendarSyncServiceProvider);
  return syncService.detectConflicts();
});

/// Backup, restore & RFC 5545 calendar export service provider.
final backupServiceProvider = Provider<BackupService>((ref) {
  return const BackupService();
});

/// Native SAF file picker & system share sheet helper for backup/ICS files.
final backupFileServiceProvider = Provider<BackupFileService>((ref) {
  return const BackupFileService();
});

/// User-selected primary calendar account ID (e.g. primary Google Calendar on device).
final selectedPrimaryCalendarIdProvider = StateProvider<String?>((ref) {
  return null;
});

/// Resolves the active primary Google/local calendar on the device:
/// prefers [selectedPrimaryCalendarIdProvider], then the default `'Syncro'`
/// Google calendar, then primary `@gmail.com` account, then first writable.
final activePrimaryCalendarProvider = Provider<ExternalCalendar?>((ref) {
  final calendars = ref.watch(externalCalendarsFutureProvider).valueOrNull ??
      const <ExternalCalendar>[];
  if (calendars.isEmpty) return null;

  final selectedId = ref.watch(selectedPrimaryCalendarIdProvider);
  if (selectedId != null) {
    final match = calendars.where((c) => c.id == selectedId).firstOrNull;
    if (match != null) return match;
  }

  final nonSyncroLocalWritable = calendars
      .where((c) =>
          !c.isReadOnly &&
          !c.name.startsWith('Syncro —') &&
          c.accountName != 'Syncro' &&
          c.accountName != 'Syncro Local')
      .toList();

  final defaultSyncroCal = nonSyncroLocalWritable
      .where((c) => c.name.trim().toLowerCase() == 'syncro')
      .firstOrNull;
  if (defaultSyncroCal != null) return defaultSyncroCal;

  final gmailPrimary = nonSyncroLocalWritable
      .where((c) =>
          c.name.contains('@gmail.com') ||
          (c.accountName?.contains('@gmail.com') ?? false))
      .firstOrNull;

  return gmailPrimary ??
      nonSyncroLocalWritable.firstOrNull ??
      calendars.first;
});

/// Controls whether external Google/device calendar events are rendered directly in Tab 1 (Agenda).
/// Disabled by default so users only see external calendar events after explicitly confirming.
final showExternalEventsInAgendaProvider = StateProvider<bool>((ref) {
  return false;
});

/// Fetches live external events from connected device calendars (excluding Syncro's own synced copies)
/// so the user can view their real Google Calendar schedule directly inside Syncro's Agenda.
final externalCalendarEventsProvider =
    FutureProvider<List<ExternalCalendarEvent>>((ref) async {
  final showExternal = ref.watch(showExternalEventsInAgendaProvider);
  if (!showExternal) return const [];

  final appointments =
      ref.watch(appointmentsStreamProvider).valueOrNull ?? const <Appointment>[];
  final calendars = await ref.watch(externalCalendarsFutureProvider.future);
  if (calendars.isEmpty) return const [];

  final client = ref.watch(calendarClientProvider);
  final knownSyncroIds = <String>{
    for (final a in appointments)
      if (a.externalCalendarEventId != null) a.externalCalendarEventId!,
  };

  final now = DateTime.now();
  final range = TimeRange(
    start: DateTime(now.year, now.month - 1, 1),
    end: DateTime(now.year, now.month + 4, 28, 23, 59),
  );

  final List<ExternalCalendarEvent> allExternal = [];
  for (final cal in calendars) {
    if (cal.accountName == 'Syncro' ||
        cal.accountName == 'Syncro Local' ||
        cal.name.startsWith('Syncro —')) {
      continue;
    }
    final events = await client.retrieveEvents(
      calendarId: cal.id,
      range: range,
    );
    for (final evt in events) {
      if (evt.externalEventId != null &&
          knownSyncroIds.contains(evt.externalEventId)) {
        continue;
      }
      allExternal.add(evt);
    }
  }

  allExternal.sort((a, b) => a.timeRange.compareTo(b.timeRange));
  return allExternal;
});

/// Advance notification reminder lead time in minutes before scheduled events.
final reminderLeadMinutesProvider = StateProvider<int>((ref) {
  return 30;
});

/// Tracks whether a calendar sync operation is currently executing.
final calendarSyncInProgressProvider = StateProvider<bool>((ref) => false);

/// Stores the latest error message if a calendar sync failed.
final calendarLastSyncErrorProvider = StateProvider<String?>((ref) => null);

/// High-level state categories for the top AppBar live sync badge.
enum SyncBadgeKind {
  syncing,
  conflicts,
  error,
  cloudSynced,
  localConnected,
  disconnected,
}

/// Immutable snapshot driving the top AppBar live sync status pill.
class SyncBadgeState {
  final SyncBadgeKind kind;
  final int conflictCount;
  final String? detail;

  const SyncBadgeState({
    required this.kind,
    this.conflictCount = 0,
    this.detail,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SyncBadgeState &&
          kind == other.kind &&
          conflictCount == other.conflictCount &&
          detail == other.detail;

  @override
  int get hashCode => Object.hash(kind, conflictCount, detail);
}

/// Computes the live sync status badge from sync progress, detected conflicts,
/// sync errors, Google Cloud sign-in, and connected local/external calendars.
final syncBadgeStateProvider = Provider<SyncBadgeState>((ref) {
  final isSyncing = ref.watch(calendarSyncInProgressProvider);
  final calendarsAsync = ref.watch(externalCalendarsFutureProvider);
  if (isSyncing) {
    return const SyncBadgeState(kind: SyncBadgeKind.syncing);
  }

  final conflicts =
      ref.watch(calendarConflictsProvider).valueOrNull ?? const {};
  if (conflicts.isNotEmpty) {
    return SyncBadgeState(
      kind: SyncBadgeKind.conflicts,
      conflictCount: conflicts.length,
    );
  }

  final lastError = ref.watch(calendarLastSyncErrorProvider);
  if (lastError != null || calendarsAsync.hasError) {
    return SyncBadgeState(
      kind: SyncBadgeKind.error,
      detail: lastError ?? calendarsAsync.error?.toString(),
    );
  }

  final cloudEmail = ref.watch(googleCloudConnectedEmailProvider);
  if (cloudEmail != null && cloudEmail.trim().isNotEmpty) {
    return SyncBadgeState(
      kind: SyncBadgeKind.cloudSynced,
      detail: cloudEmail,
    );
  }

  final activePrimary = ref.watch(activePrimaryCalendarProvider);
  if (activePrimary != null) {
    return SyncBadgeState(
      kind: SyncBadgeKind.localConnected,
      detail: activePrimary.name,
    );
  }

  return const SyncBadgeState(kind: SyncBadgeKind.disconnected);
});

/// Runs [CalendarSyncService.syncAll] while updating
/// [calendarSyncInProgressProvider] and [calendarLastSyncErrorProvider].
Future<CalendarSyncResult> runTrackedCalendarSync(WidgetRef ref) async {
  if (ref.read(calendarSyncInProgressProvider)) {
    return const CalendarSyncResult();
  }
  ref.read(calendarSyncInProgressProvider.notifier).state = true;
  ref.read(calendarLastSyncErrorProvider.notifier).state = null;
  try {
    return await ref
        .read(calendarSyncServiceProvider)
        .syncAll()
        .timeout(const Duration(seconds: 25));
  } catch (e) {
    ref.read(calendarLastSyncErrorProvider.notifier).state = e.toString();
    rethrow;
  } finally {
    ref.read(calendarSyncInProgressProvider.notifier).state = false;
  }
}

/// Provides the currently selected bottom navigation tab index.
final selectedTabIndexProvider = StateProvider<int>((ref) => 0);

/// Tracks whether the user has scrolled down in a scrollable list so the
/// Floating Action Button docks/sticks into the Floating Glass Bottom Bar.
final isActionDockedProvider = StateProvider<bool>((ref) => false);

/// Optional entity ID requested by another tab (e.g. People -> Quick Schedule)
/// to preselect when [SchedulerScreen] renders.
final schedulerPreselectedEntityIdProvider =
    StateProvider<String?>((ref) => null);
