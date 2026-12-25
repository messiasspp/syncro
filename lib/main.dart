import 'dart:io';
import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/l10n/app_strings.dart';
import 'core/services/local_notification_service.dart';
import 'core/theme/syncro_theme.dart';
import 'core/widgets/glass_container.dart';
import 'core/widgets/windowed_pager.dart';
import 'features/scheduling/domain/models/conflict_report.dart';
import 'features/scheduling/domain/models/entity.dart';
import 'features/scheduling/domain/models/event_type.dart';
import 'features/scheduling/presentation/providers/preferences_persistence.dart';
import 'features/scheduling/presentation/providers/scheduling_providers.dart';
export 'features/scheduling/presentation/providers/scheduling_providers.dart'
    show isActionDockedProvider, selectedTabIndexProvider;
import 'features/scheduling/presentation/screens/agenda_screen.dart';
import 'features/scheduling/presentation/screens/entities_screen.dart';
import 'features/scheduling/presentation/screens/event_types_screen.dart';
import 'features/scheduling/presentation/screens/scheduler_screen.dart';
import 'features/scheduling/presentation/screens/settings_screen.dart';
import 'features/scheduling/presentation/widgets/calendar_connect_sheet.dart';
import 'features/scheduling/presentation/widgets/conflict_resolution_sheet.dart';
import 'features/scheduling/presentation/widgets/quick_create_event_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Smooths touch input sampling against 120Hz VSync ticks
  GestureBinding.instance.resamplingEnabled = true;
  runApp(
    const ProviderScope(
      child: SyncroApp(),
    ),
  );
}

class SyncroApp extends ConsumerWidget {
  const SyncroApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(preferencesHydrationProvider);
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      title: 'Syncro',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: SyncroTheme.lightTheme,
      darkTheme: SyncroTheme.darkTheme,
      home: const SyncroHomeScreen(),
    );
  }
}

/// Live App UI Root: SyncroHomeScreen (with floating glass navigation)

class SyncroHomeScreen extends ConsumerStatefulWidget {
  const SyncroHomeScreen({super.key});

  @override
  ConsumerState<SyncroHomeScreen> createState() => _SyncroHomeScreenState();
}

class _SyncroHomeScreenState extends ConsumerState<SyncroHomeScreen>
    with WidgetsBindingObserver {
  ScrollPosition? _activeVerticalScrollPosition;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Auto-connect and sync to device/Google calendars on mobile app startup
    if (Platform.isAndroid || Platform.isIOS) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await LocalNotificationService.instance.requestPermission();
        if (!mounted) return;
        await ref.read(calendarClientProvider).requestPermissions();
        ref.invalidate(externalCalendarsFutureProvider);
        if (!mounted) return;
        final cloudSvc = ref.read(googleCloudCalendarServiceProvider);
        final restored = await cloudSvc.tryRestoreSilentSignIn();
        if (restored && mounted) {
          ref.read(googleCloudConnectedEmailProvider.notifier).state =
              cloudSvc.signedInEmail;
          try {
            await ref
                .read(calendarSyncServiceProvider)
                .ensureDefaultSyncroCalendar();
          } catch (_) {}
        }
        if (!mounted) return;
        try {
          await ref.read(externalCalendarsFutureProvider.future);
        } catch (_) {}
        try {
          await runTrackedCalendarSync(ref);
        } catch (_) {}
        ref.invalidate(externalCalendarsFutureProvider);
        ref.invalidate(externalCalendarEventsProvider);
        ref.invalidate(calendarConflictsProvider);
        if (!mounted) return;
        await ref.read(preferencesHydrationProvider.future);
        if (!mounted) return;
        try {
          final leadMinutes = ref.read(reminderLeadMinutesProvider);
          final appointments =
              await ref.read(appointmentsStreamProvider.future);
          final eventTypes = await ref.read(eventTypesStreamProvider.future);
          final entities = await ref.read(entitiesStreamProvider.future);
          await LocalNotificationService.instance.syncUpcomingReminders(
            appointments: appointments,
            leadMinutes: leadMinutes,
            eventTypesById: {for (final et in eventTypes) et.id: et},
            entitiesById: {for (final e in entities) e.id: e},
          );
        } catch (_) {}
        if (!mounted) return;
        try {
          final conflicts = await ref.read(calendarConflictsProvider.future);
          if (conflicts.isNotEmpty && mounted) {
            final first = conflicts.values.first;
            final strings = ref.read(appStringsProvider);
            await LocalNotificationService.instance.showNotification(
              id: 201,
              title: strings.isPt
                  ? 'Conflito de Agenda no Syncro'
                  : 'Syncro Calendar Conflict',
              body: strings.isPt
                  ? '${conflicts.length} conflito(s) detectado(s): "${first.conflictingEvent.title}". Toque para resolver.'
                  : '${conflicts.length} collision(s) detected: "${first.conflictingEvent.title}". Tap to resolve.',
            );
          }
        } catch (_) {}
        if (!restored && mounted) {
          CalendarConnectSheet.show(context);
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Re-evaluate external calendar collisions & live Google events when returning to Syncro
      ref.invalidate(calendarConflictsProvider);
      ref.invalidate(externalCalendarsFutureProvider);
      ref.invalidate(externalCalendarEventsProvider);
    }
  }

  static const List<Widget> _screens = [
    AgendaScreen(key: ValueKey('tab_agenda')),
    EventTypesScreen(key: ValueKey('tab_event_types')),
    EntitiesScreen(key: ValueKey('tab_entities')),
    SchedulerScreen(key: ValueKey('tab_scheduler')),
    SettingsScreen(key: ValueKey('tab_settings')),
  ];

  void _scrollToTop() {
    HapticFeedback.mediumImpact();
    // Bring every windowed list back to its true first page.
    final wasShifted = WindowedPager.resetAllLive();
    final pos = _activeVerticalScrollPosition;
    if (pos != null && pos.hasPixels) {
      if (wasShifted) {
        // The top items were trimmed from the window, so animating through
        // the remounted content makes no sense: jump straight to the top.
        pos.jumpTo(0.0);
      } else {
        pos.animateTo(
          0.0,
          duration: const Duration(milliseconds: 460),
          curve: Curves.easeOutCubic,
        );
      }
    }
    ref.read(isActionDockedProvider.notifier).state = false;
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final selectedIndex = ref.watch(selectedTabIndexProvider);
    final isActionDocked = ref.watch(isActionDockedProvider);
    final syncBadge = ref.watch(syncBadgeStateProvider);
    final eventTypes =
        ref.watch(eventTypesStreamProvider).valueOrNull ?? const <EventType>[];
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final tabLabels = [
      strings.tabAgenda,
      strings.tabEventTypes,
      strings.tabEntities,
      strings.tabScheduler,
      strings.tabSettings,
    ];

    final (
      String? actionLabel,
      IconData actionIcon,
      VoidCallback? onActionTap
    ) = switch (selectedIndex) {
      0 => (
          strings.quickScheduleButton,
          Icons.add_rounded,
          () => QuickCreateEventSheet.show(
                context,
                onOpenSmartScheduler: () {
                  ref.read(isActionDockedProvider.notifier).state = false;
                  ref.read(selectedTabIndexProvider.notifier).state = 3;
                },
              ),
        ),
      1 => (
          strings.newEventTypeButton,
          Icons.add_rounded,
          () => EventTypesScreen.showCreateEventTypeDialog(
                context,
                ref,
                strings,
              )
        ),
      2 => (
          strings.newEntityButton,
          Icons.person_add_alt_1_rounded,
          () => EntitiesScreen.showCreateEntityDialog(
                context,
                ref,
                strings,
                eventTypes,
              )
        ),
      _ => (null, Icons.add_rounded, null),
    };

    return Scaffold(
      extendBody: true,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        flexibleSpace: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
            child: Container(
              decoration: BoxDecoration(
                color: (isDark
                        ? SyncroColors.darkCanvas
                        : SyncroColors.lightCanvas)
                    .withValues(alpha: 0.72),
                border: Border(
                  bottom: BorderSide(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.10)
                        : SyncroColors.electricIndigo.withValues(alpha: 0.12),
                  ),
                ),
              ),
            ),
          ),
        ),
        title: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: SyncroColors.clinicalEmerald,
                boxShadow: [
                  BoxShadow(
                    color: SyncroColors.clinicalEmerald.withValues(alpha: 0.7),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
            Text(
              strings.appTitle,
              style: const TextStyle(
                fontWeight: FontWeight.w900,
                fontSize: 20,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primary
                      .withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.32),
                  ),
                ),
                child: Text(
                  tabLabels[selectedIndex],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: _LiveSyncBadge(
              badge: syncBadge,
              strings: strings,
              onTap: () {
                if (syncBadge.kind == SyncBadgeKind.conflicts) {
                  final conflicts = ref
                          .read(calendarConflictsProvider)
                          .valueOrNull ??
                      const <String, ConflictReport>{};
                  if (conflicts.isNotEmpty) {
                    final firstConflict = conflicts.values.first;
                    final entities = ref
                            .read(entitiesStreamProvider)
                            .valueOrNull ??
                        const <Entity>[];
                    final entity = entities
                        .where((e) => e.id == firstConflict.appointment.entityId)
                        .firstOrNull;
                    final eventType = eventTypes
                        .where((et) =>
                            et.id == firstConflict.appointment.eventTypeId)
                        .firstOrNull;
                    ConflictResolutionSheet.show(
                      context,
                      conflict: firstConflict,
                      entity: entity,
                      eventType: eventType,
                      strings: strings,
                    );
                    return;
                  }
                }
                CalendarConnectSheet.show(context);
              },
            ),
          ),
        ],
      ),
      body: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical) {
            final ctx = notification.context;
            if (ctx is StatefulElement && ctx.state is ScrollableState) {
              _activeVerticalScrollPosition =
                  (ctx.state as ScrollableState).position;
            } else if (ctx != null) {
              _activeVerticalScrollPosition = Scrollable.maybeOf(ctx)?.position;
            }

            final hasScrollSpace = notification.metrics.maxScrollExtent > 20;
            final shouldDock =
                hasScrollSpace && notification.metrics.pixels > 28;
            if (shouldDock != isActionDocked) {
              ref.read(isActionDockedProvider.notifier).state = shouldDock;
            }
          }
          return false;
        },
        child: AmbientMeshBackground(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _screens[selectedIndex],
          ),
        ),
      ),
      bottomNavigationBar: FloatingGlassNavBar(
        selectedIndex: selectedIndex,
        isActionDocked: isActionDocked,
        actionLabel: actionLabel,
        actionIcon: actionIcon,
        onActionTap: onActionTap,
        onScrollToTopTap: _scrollToTop,
        onDestinationSelected: (idx) {
          ref.read(isActionDockedProvider.notifier).state = false;
          ref.read(selectedTabIndexProvider.notifier).state = idx;
        },
        destinations: [
          GlassNavDestination(
            icon: Icons.calendar_month_outlined,
            activeIcon: Icons.calendar_month_rounded,
            label: strings.tabAgenda,
          ),
          GlassNavDestination(
            icon: Icons.category_outlined,
            activeIcon: Icons.category_rounded,
            label: strings.tabEventTypes,
          ),
          GlassNavDestination(
            icon: Icons.people_outline_rounded,
            activeIcon: Icons.people_rounded,
            label: strings.tabEntities,
          ),
          GlassNavDestination(
            icon: Icons.auto_awesome_outlined,
            activeIcon: Icons.auto_awesome_rounded,
            label: strings.tabScheduler,
          ),
          GlassNavDestination(
            icon: Icons.settings_outlined,
            activeIcon: Icons.settings_rounded,
            label: strings.tabSettings,
          ),
        ],
      ),
    );
  }
}

class _LiveSyncBadge extends StatelessWidget {
  final SyncBadgeState badge;
  final AppStrings strings;
  final VoidCallback onTap;

  const _LiveSyncBadge({
    required this.badge,
    required this.strings,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (Color color, IconData icon, String label) = switch (badge.kind) {
      SyncBadgeKind.syncing => (
          SyncroColors.electricIndigo,
          Icons.sync_rounded,
          strings.syncingBadge,
        ),
      SyncBadgeKind.conflicts => (
          SyncroColors.coralAlert,
          Icons.warning_amber_rounded,
          strings.conflictsBadge(badge.conflictCount),
        ),
      SyncBadgeKind.error => (
          SyncroColors.amberSuggested,
          Icons.cloud_off_rounded,
          strings.syncErrorBadge,
        ),
      SyncBadgeKind.cloudSynced => (
          SyncroColors.clinicalEmerald,
          Icons.cloud_done_rounded,
          strings.syncedBadge,
        ),
      SyncBadgeKind.localConnected => (
          SyncroColors.clinicalEmerald,
          Icons.event_available_rounded,
          strings.localCalendarBadge,
        ),
      SyncBadgeKind.disconnected => (
          SyncroColors.amberSuggested,
          Icons.cloud_queue_rounded,
          strings.connectCalendarBadge,
        ),
    };

    return AnimatedScaleTap(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.40)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (badge.kind == SyncBadgeKind.syncing)
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              )
            else
              Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
