import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/services/backup_file_service.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../domain/models/entity.dart';
import '../../domain/models/event_type.dart';
import '../../domain/models/work_schedule.dart';
import '../../domain/services/backup_service.dart';
import '../providers/preferences_persistence.dart';
import '../providers/scheduling_providers.dart';
import '../widgets/calendar_cleanup_sheet.dart';
import 'work_schedule_screen.dart';

/// Tab 5: Glassmorphic Control Center Settings (Theme, Localization, Work Schedule, Connected Calendars).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(appStringsProvider);
    final currentLang = ref.watch(appLanguageProvider);
    final use24Hour = ref.watch(use24HourFormatProvider);
    final themeMode = ref.watch(themeModeProvider);
    final workScheduleAsync = ref.watch(workScheduleStreamProvider);
    final calendarsAsync = ref.watch(externalCalendarsFutureProvider);
    final workSchedule = workScheduleAsync.valueOrNull ?? const WorkSchedule();
    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight + 14;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, 115),
      children: [
        // 1. Visual Appearance & Theme Selector
        StaggeredReveal(
          index: 0,
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.palette_outlined,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.appearanceSectionTitle,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _ThemeOptionCard(
                        icon: Icons.dark_mode_rounded,
                        label: strings.darkGlassThemeLabel,
                        isSelected: themeMode == ThemeMode.dark,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          ref.read(themeModeProvider.notifier).state =
                              ThemeMode.dark;
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _ThemeOptionCard(
                        icon: Icons.light_mode_rounded,
                        label: strings.lightGlassThemeLabel,
                        isSelected: themeMode == ThemeMode.light,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          ref.read(themeModeProvider.notifier).state =
                              ThemeMode.light;
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 2. Language & Time Format Section
        StaggeredReveal(
          index: 1,
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.language_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.languageSectionTitle,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedButton<AppLanguage>(
                  segments: AppLanguage.values
                      .map(
                        (lang) => ButtonSegment<AppLanguage>(
                          value: lang,
                          label: Text(lang.label),
                          icon: const Icon(Icons.translate_rounded, size: 17),
                        ),
                      )
                      .toList(),
                  selected: {currentLang},
                  onSelectionChanged: (selection) {
                    HapticFeedback.selectionClick();
                    ref.read(appLanguageProvider.notifier).state =
                        selection.first;
                  },
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    strings.use24HourLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  value: use24Hour,
                  onChanged: (value) {
                    HapticFeedback.selectionClick();
                    ref.read(use24HourFormatProvider.notifier).state = value;
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 3. Primary Work Schedule Summary Card -> opens dedicated WorkScheduleScreen
        StaggeredReveal(
          index: 2,
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: 20,
            onTap: () => WorkScheduleScreen.open(
              context,
              initialSchedule: workSchedule,
            ),
            child: Builder(
              builder: (context) {
                final activeDays = workSchedule.effectiveWorkDays;
                final weeklyHours = workSchedule.totalWeeklyWorkHours;
                final hoursBadge = activeDays.isEmpty
                    ? (strings.isPt ? 'Sem jornada' : 'No workdays')
                    : (weeklyHours == weeklyHours.roundToDouble()
                        ? '${weeklyHours.round()}h/${strings.isPt ? "sem" : "wk"}'
                        : '${weeklyHours.toStringAsFixed(1)}h/${strings.isPt ? "sem" : "wk"}');

                String formatHourMin(int h, int m) {
                  if (strings.use24Hour) {
                    return '${h.toString().padLeft(2, '0')}:'
                        '${m.toString().padLeft(2, '0')}';
                  }
                  final period = h >= 12 ? 'PM' : 'AM';
                  final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
                  return '$h12:${m.toString().padLeft(2, '0')} $period';
                }

                final workSummaryLine = activeDays.isEmpty
                    ? (strings.isPt
                        ? 'Nenhum dia de trabalho ativo'
                        : 'No workdays configured')
                    : (workSchedule.hasCustomPerDayShifts
                        ? (strings.isPt
                            ? 'Turnos personalizados por dia (${activeDays.length} ${activeDays.length == 1 ? "dia" : "dias"})'
                            : 'Custom per-day shifts (${activeDays.length} ${activeDays.length == 1 ? "day" : "days"})')
                        : '${strings.workHoursRangeLabel}: '
                            '${formatHourMin(workSchedule.startHour, workSchedule.startMinute)} – '
                            '${formatHourMin(workSchedule.endHour, workSchedule.endMinute)}');

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.work_outline_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            strings.workScheduleSectionTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: (activeDays.isEmpty
                                    ? SyncroColors.amberSuggested
                                    : SyncroColors.clinicalEmerald)
                                .withValues(alpha: 0.14),
                          ),
                          child: Text(
                            hoursBadge,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: activeDays.isEmpty
                                  ? SyncroColors.amberSuggested
                                  : SyncroColors.clinicalEmerald,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final day in const [
                          DateTime.sunday,
                          DateTime.monday,
                          DateTime.tuesday,
                          DateTime.wednesday,
                          DateTime.thursday,
                          DateTime.friday,
                          DateTime.saturday,
                        ])
                          _WeekdayOrb(
                            label: strings.weekdayName(day, short: true),
                            isSelected: activeDays.contains(day),
                            onTap: () => WorkScheduleScreen.open(
                              context,
                              initialSchedule: workSchedule,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      workSummaryLine,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${strings.isPt ? "Janela ativa" : "Awake window"}: '
                      '${formatHourMin(workSchedule.wakingHour, workSchedule.wakingMinute)} – '
                      '${formatHourMin(workSchedule.sleepHour, workSchedule.sleepMinute)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        label: Text(
                          strings.isPt
                              ? 'Editar Dias e Horários'
                              : 'Edit Workdays & Hours',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        onPressed: () => WorkScheduleScreen.open(
                          context,
                          initialSchedule: workSchedule,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 4. Connected Device Calendars & Two-Way Sync
        StaggeredReveal(
          index: 3,
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.connectedCalendarsSectionTitle,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                calendarsAsync.when(
                  data: (calendars) {
                    if (calendars.isEmpty) {
                      return Text(
                        strings.isPt
                            ? 'Nenhum calendário nativo detectado ainda. Clique em Sincronizar Agora para criar sub-calendários dedicados.'
                            : 'No device calendars detected yet. Tap Sync below to provision dedicated sub-calendars.',
                        style: Theme.of(context).textTheme.bodySmall,
                      );
                    }
                    return Column(
                      children: calendars
                          .map(
                            (cal) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.event_available_rounded,
                                size: 20,
                                color: SyncroColors.clinicalEmerald,
                              ),
                              title: Text(
                                cal.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${cal.accountName ?? "Local"} • ID: ${cal.id}',
                              ),
                              trailing: Icon(
                                cal.isReadOnly
                                    ? Icons.lock_outline
                                    : Icons.sync_rounded,
                                size: 18,
                              ),
                            ),
                          )
                          .toList(),
                    );
                  },
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  ),
                  error: (e, _) => Text(
                    strings.isPt ? 'Erro: $e' : 'Error: $e',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      HapticFeedback.mediumImpact();
                      final result = await runTrackedCalendarSync(ref);
                      ref.invalidate(externalCalendarsFutureProvider);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Synced: ${result.pushedAppointmentsCount} pushed, '
                              '${result.updatedAppointmentsCount} updated, '
                              '${result.createdCalendarsCount} sub-calendars created.',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.sync_rounded),
                    label: Text(
                      strings.syncNowButton,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  strings.isPt
                      ? 'Lembrete Antecipado de Eventos'
                      : 'Advance Event Reminder',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final option in const [
                      (minutes: 15, label: '15m'),
                      (minutes: 30, label: '30m'),
                      (minutes: 60, label: '1h'),
                      (minutes: 1440, label: '1d'),
                    ])
                      ChoiceChip(
                        label: Text(
                          option.label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        selected:
                            ref.watch(reminderLeadMinutesProvider) ==
                            option.minutes,
                        onSelected: (selected) async {
                          if (!selected) return;
                          HapticFeedback.selectionClick();
                          ref
                              .read(reminderLeadMinutesProvider.notifier)
                              .state = option.minutes;
                          try {
                            final appointments = await ref.read(
                              appointmentsStreamProvider.future,
                            );
                            final eventTypes = await ref.read(
                              eventTypesStreamProvider.future,
                            );
                            final entities = await ref.read(
                              entitiesStreamProvider.future,
                            );
                            await LocalNotificationService.instance
                                .syncUpcomingReminders(
                              appointments: appointments,
                              leadMinutes: option.minutes,
                              eventTypesById: {
                                for (final et in eventTypes) et.id: et,
                              },
                              entitiesById: {for (final e in entities) e.id: e},
                            );
                          } catch (_) {}
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                strings.isPt
                                    ? 'Lembretes atualizados (${option.label} antes).'
                                    : 'Reminders updated (${option.label} before).',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        },
                      ),
                  ],
                ),
                if (!kIsWeb && Platform.isAndroid)
                  _AndroidExactAlarmHint(strings: strings),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      HapticFeedback.mediumImpact();
                      await LocalNotificationService.instance
                          .requestPermission();
                      await LocalNotificationService.instance.showNotification(
                        id: 901,
                        title: strings.isPt
                            ? 'Alerta Syncro Ativo!'
                            : 'Syncro Smart Alert Active!',
                        body: strings.isPt
                            ? 'Lembretes e alertas de conflito de agenda estão funcionando.'
                            : 'Appointment reminders and Google Calendar conflict alerts are ready.',
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              strings.isPt
                                  ? 'Notificação local enviada!'
                                  : 'Test push notification sent!',
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.notifications_active_rounded),
                    label: Text(
                      strings.isPt
                          ? 'Testar Notificação Local'
                          : 'Send Test Push Notification',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SyncroColors.coralAlert,
                      side: BorderSide(
                        color: SyncroColors.coralAlert.withValues(alpha: 0.55),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      HapticFeedback.heavyImpact();
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          title: Row(
                            children: [
                              const Icon(
                                Icons.cleaning_services_rounded,
                                color: SyncroColors.coralAlert,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  strings.startFreshConfirmTitle,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          content: Text(strings.startFreshConfirmMessage),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: Text(strings.cancelAction),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: SyncroColors.coralAlert,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: Text(
                                strings.isPt
                                    ? 'Sim, Limpar Tudo'
                                    : 'Yes, Clear All',
                              ),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true) return;
                      try {
                        final syncSvc = ref.read(calendarSyncServiceProvider);
                        final audit = await syncSvc.auditSyncroCalendarData();
                        if (audit.syncroEventsInUserCalendars.isNotEmpty) {
                          await syncSvc.cleanSyncroCalendarData(
                            calendarIdsToDelete: const [],
                            eventsToDelete: audit.syncroEventsInUserCalendars,
                          );
                        }
                      } catch (_) {}
                      final repo = ref.read(schedulingRepositoryProvider);
                      await repo.clearAllData();
                      await repo.saveWorkSchedule(const WorkSchedule());
                      ref.invalidate(eventTypesStreamProvider);
                      ref.invalidate(entitiesStreamProvider);
                      ref.invalidate(protocolEnrollmentsStreamProvider);
                      ref.invalidate(appointmentsStreamProvider);
                      ref.invalidate(externalCalendarEventsProvider);
                      ref.invalidate(calendarConflictsProvider);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(strings.startFreshSuccess)),
                        );
                      }
                    },
                    icon: const Icon(Icons.cleaning_services_rounded),
                    label: Text(
                      strings.startFreshButton,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SyncroColors.amberSuggested,
                      side: BorderSide(
                        color:
                            SyncroColors.amberSuggested.withValues(alpha: 0.55),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () {
                      CalendarCleanupSheet.show(context);
                    },
                    icon: const Icon(Icons.delete_sweep_rounded),
                    label: Text(
                      strings.isPt
                          ? 'Limpar Calendários e Eventos do Syncro'
                          : 'Clean Syncro Calendars & Events',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 5. Data Management, Full Backup & Standard ICS Export
        StaggeredReveal(
          index: 4,
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.backup_table_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.dataManagementSectionTitle,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // Export JSON Card
                _DataActionTile(
                  icon: Icons.data_object_rounded,
                  title: strings.exportJsonLabel,
                  subtitle: strings.exportJsonSubtitle,
                  buttonLabel: strings.copyJsonAction,
                  accentColor: Theme.of(context).colorScheme.primary,
                  onTap: () async {
                    HapticFeedback.lightImpact();
                    final repo = ref.read(schedulingRepositoryProvider);
                    final backupService = ref.read(backupServiceProvider);
                    final backupFileService =
                        ref.read(backupFileServiceProvider);
                    final json = await backupService.exportBackupJson(repo);
                    if (context.mounted) {
                      _showExportDialog(
                        context,
                        title: strings.exportJsonLabel,
                        content: json,
                        filename:
                            'syncro_backup_${DateTime.now().millisecondsSinceEpoch}.json',
                        mimeType: 'application/json',
                        strings: strings,
                        backupService: backupService,
                        backupFileService: backupFileService,
                      );
                    }
                  },
                ),
                const SizedBox(height: 10),
                // Export ICS Card
                _DataActionTile(
                  icon: Icons.calendar_month_rounded,
                  title: strings.exportIcsLabel,
                  subtitle: strings.exportIcsSubtitle,
                  buttonLabel: strings.copyIcsAction,
                  accentColor: SyncroColors.clinicalEmerald,
                  onTap: () async {
                    HapticFeedback.lightImpact();
                    final repo = ref.read(schedulingRepositoryProvider);
                    final backupService = ref.read(backupServiceProvider);
                    final backupFileService =
                        ref.read(backupFileServiceProvider);
                    final ics = await backupService.exportIcs(repo);
                    if (context.mounted) {
                      _showExportDialog(
                        context,
                        title: strings.exportIcsLabel,
                        content: ics,
                        filename:
                            'syncro_calendar_${DateTime.now().millisecondsSinceEpoch}.ics',
                        mimeType: 'text/calendar',
                        strings: strings,
                        backupService: backupService,
                        backupFileService: backupFileService,
                      );
                    }
                  },
                ),
                const SizedBox(height: 10),
                // Restore JSON Card
                _DataActionTile(
                  icon: Icons.restore_page_rounded,
                  title: strings.importJsonLabel,
                  subtitle: strings.importJsonSubtitle,
                  buttonLabel: strings.pasteAndImportAction,
                  accentColor: SyncroColors.amberSuggested,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    _showImportDialog(context, ref, strings: strings);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // 6. Dynamic Message Template Customizer (WhatsApp / SMS / Email)
        StaggeredReveal(
          index: 5,
          child: GlassContainer(
            padding: const EdgeInsets.all(16),
            borderRadius: 20,
            child: Builder(
              builder: (context) {
                final activeTone = ref.watch(activeMessageToneProvider);
                final customTemplate = ref.watch(customMessageTemplateProvider);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            strings.isPt
                                ? 'Templates de Mensagem (WhatsApp / SMS)'
                                : 'Dynamic Message Templates (WhatsApp / SMS)',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final (tone, label) in [
                          (
                            MessageTone.friendly,
                            strings.isPt ? 'Casual' : 'Friendly',
                          ),
                          (
                            MessageTone.clinical,
                            strings.isPt ? 'Clínico' : 'Clinical',
                          ),
                          (
                            MessageTone.reminder,
                            strings.isPt ? 'Lembrete' : 'Reminder',
                          ),
                          (
                            MessageTone.custom,
                            strings.isPt ? 'Personalizado' : 'Custom',
                          ),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: activeTone == tone,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              ref
                                  .read(activeMessageToneProvider.notifier)
                                  .state = tone;
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _DataActionTile(
                      icon: Icons.edit_note_rounded,
                      title: strings.isPt
                          ? 'Editor de Template com Variáveis'
                          : 'Variable Template Editor',
                      subtitle: customTemplate != null &&
                              customTemplate.trim().isNotEmpty
                          ? customTemplate
                          : '{name}, {category}, {date}, {time}, {visit}',
                      buttonLabel: strings.isPt ? 'Editar' : 'Edit',
                      accentColor: SyncroColors.amethystViolet,
                      onTap: () {
                        HapticFeedback.lightImpact();
                        _showCustomTemplateDialog(
                          context,
                          ref,
                          strings: strings,
                        );
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeOptionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _ThemeOptionCard({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return AnimatedScaleTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color:
              isSelected ? primary.withValues(alpha: 0.20) : Colors.transparent,
          border: Border.all(
            color: isSelected
                ? primary
                : Theme.of(context).colorScheme.outlineVariant,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: isSelected ? primary : null,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? primary : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekdayOrb extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _WeekdayOrb({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return AnimatedScaleTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 39,
        height: 39,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: isSelected
              ? LinearGradient(
                  colors: [
                    primary,
                    SyncroColors.amethystViolet,
                  ],
                )
              : null,
          border: Border.all(
            color: isSelected
                ? primary
                : Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: isSelected ? Colors.white : null,
          ),
        ),
      ),
    );
  }
}

class _DataActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String buttonLabel;
  final Color accentColor;
  final VoidCallback onTap;

  const _DataActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: accentColor.withValues(alpha: 0.16),
            ),
            child: Icon(icon, size: 20, color: accentColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.color
                        ?.withValues(alpha: 0.75),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              backgroundColor: accentColor.withValues(alpha: 0.20),
              foregroundColor: accentColor,
            ),
            onPressed: onTap,
            child: Text(
              buttonLabel,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showExportDialog(
  BuildContext context, {
  required String title,
  required String content,
  required String filename,
  required String mimeType,
  required AppStrings strings,
  required BackupService backupService,
  required BackupFileService backupFileService,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      backgroundColor: isDark ? SyncroColors.darkSurface : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(Icons.output_rounded,
              color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${content.length} ${strings.isPt ? "caracteres" : "characters"} • $filename',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            Container(
              height: 180,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.black26
                    : Colors.black.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  content,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.save_alt_rounded, size: 16),
                  label: Text(strings.isPt ? 'Salvar Arquivo' : 'Save File'),
                  onPressed: () async {
                    try {
                      final saved = await backupFileService.saveDocument(
                        filename: filename,
                        mimeType: mimeType,
                        content: content,
                        fallbackBackupService: backupService,
                      );
                      if (saved == null) return;
                      if (context.mounted) {
                        Navigator.of(dialogCtx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              strings.isPt
                                  ? 'Salvo: ${saved.displayName}'
                                  : 'Saved: ${saved.displayName}',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              strings.isPt
                                  ? 'Erro ao salvar: $e'
                                  : 'Save error: $e',
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.share_rounded, size: 16),
                  label: Text(strings.isPt ? 'Compartilhar' : 'Share'),
                  onPressed: () async {
                    try {
                      final shared = await backupFileService.shareDocument(
                        filename: filename,
                        mimeType: mimeType,
                        content: content,
                        subject: filename,
                      );
                      if (shared) {
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        return;
                      }
                      await Clipboard.setData(ClipboardData(text: content));
                      if (context.mounted) {
                        Navigator.of(dialogCtx).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(strings.copiedToClipboard)),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              strings.isPt
                                  ? 'Erro ao compartilhar: $e'
                                  : 'Share error: $e',
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: Text(strings.isPt ? 'Copiar' : 'Copy'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: content));
                    if (context.mounted) {
                      Navigator.of(dialogCtx).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(strings.copiedToClipboard)),
                      );
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(),
          child: Text(strings.cancelAction),
        ),
      ],
    ),
  );
}

Future<void> _showImportDialog(
  BuildContext context,
  WidgetRef ref, {
  required AppStrings strings,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final textController = TextEditingController();
  String? pickedFileName;

  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: isDark ? SyncroColors.darkSurface : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.restore_page_rounded,
                color: SyncroColors.amberSuggested),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.importBackupDialogTitle,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.importConfirmWarning,
                style: const TextStyle(
                  fontSize: 12,
                  color: SyncroColors.amberSuggested,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: Text(
                    strings.isPt
                        ? 'Escolher Arquivo (.json / .ics)'
                        : 'Choose File (.json / .ics)',
                  ),
                  onPressed: () async {
                    try {
                      final picked = await ref
                          .read(backupFileServiceProvider)
                          .openDocument();
                      if (picked == null) return;
                      setState(() {
                        textController.text = picked.content;
                        pickedFileName = picked.displayName;
                      });
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('${strings.importErrorBanner} $e'),
                            backgroundColor: SyncroColors.coralAlert,
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
              if (pickedFileName != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: SyncroColors.clinicalEmerald.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color:
                          SyncroColors.clinicalEmerald.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.description_outlined,
                        size: 15,
                        color: SyncroColors.clinicalEmerald,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          pickedFileName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: SyncroColors.clinicalEmerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: textController,
                maxLines: 5,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
                decoration: InputDecoration(
                  hintText: '{\n  "version": 1,\n  "workSchedule": ...\n}',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                  suffixIcon: IconButton(
                    tooltip: strings.isPt
                        ? 'Colar da Área de Transferência'
                        : 'Paste from Clipboard',
                    icon: const Icon(Icons.content_paste_rounded),
                    onPressed: () async {
                      final data =
                          await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) {
                        setState(() {
                          textController.text = data!.text!;
                          pickedFileName = null;
                        });
                      }
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(strings.cancelAction),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SyncroColors.coralAlert,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final raw = textController.text.trim();
              if (raw.isEmpty) return;
              try {
                final repo = ref.read(schedulingRepositoryProvider);
                final backupService = ref.read(backupServiceProvider);
                final isIcs = raw.startsWith('BEGIN:VCALENDAR') ||
                    (pickedFileName?.toLowerCase().endsWith('.ics') ?? false);

                late final String feedbackMessage;
                if (isIcs) {
                  var eventTypes = await repo.getAllEventTypes();
                  var entities = await repo.getAllEntities();
                  String defaultEventTypeId;
                  if (eventTypes.isEmpty) {
                    defaultEventTypeId =
                        'et_ics_${DateTime.now().millisecondsSinceEpoch}';
                    await repo.upsertEventType(
                      EventType(
                        id: defaultEventTypeId,
                        name: strings.isPt ? 'Geral' : 'General',
                        code: 'GEN',
                        minDuration: const Duration(minutes: 60),
                        maxDuration: const Duration(minutes: 60),
                      ),
                    );
                  } else {
                    defaultEventTypeId = eventTypes.first.id;
                  }

                  String defaultEntityId;
                  if (entities.isEmpty) {
                    defaultEntityId =
                        'ent_ics_${DateTime.now().millisecondsSinceEpoch}';
                    await repo.upsertEntity(
                      Entity(
                        id: defaultEntityId,
                        name: strings.isPt
                            ? 'Calendário Importado'
                            : 'Imported Calendar',
                        defaultEventTypeId: defaultEventTypeId,
                      ),
                    );
                  } else {
                    defaultEntityId = entities.first.id;
                  }

                  final imported = await backupService.importIcs(
                    repo,
                    raw,
                    defaultEventTypeId: defaultEventTypeId,
                    defaultEntityId: defaultEntityId,
                  );
                  feedbackMessage = strings.isPt
                      ? '${imported.length} evento(s) importado(s) do .ics!'
                      : 'Imported ${imported.length} event(s) from .ics!';
                } else {
                  final summary =
                      await backupService.importBackupJson(repo, raw);
                  ref.invalidate(preferencesHydrationProvider);
                  feedbackMessage = strings.isPt
                      ? '${strings.importSuccessBanner} (${summary.eventTypesCount} grupos, ${summary.entitiesCount} pessoas, ${summary.appointmentsCount} eventos)'
                      : '${strings.importSuccessBanner} (${summary.eventTypesCount} groups, ${summary.entitiesCount} people, ${summary.appointmentsCount} events)';
                }

                ref.invalidate(workScheduleStreamProvider);
                ref.invalidate(eventTypesStreamProvider);
                ref.invalidate(entitiesStreamProvider);
                ref.invalidate(protocolEnrollmentsStreamProvider);
                ref.invalidate(appointmentsStreamProvider);
                ref.invalidate(calendarConflictsProvider);

                if (context.mounted) {
                  Navigator.of(dialogCtx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(feedbackMessage)),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('${strings.importErrorBanner} $e'),
                      backgroundColor: SyncroColors.coralAlert,
                    ),
                  );
                }
              }
            },
            child: Text(strings.pasteAndImportAction),
          ),
        ],
      ),
    ),
  );
}

Future<void> _showCustomTemplateDialog(
  BuildContext context,
  WidgetRef ref, {
  required AppStrings strings,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final current = ref.read(customMessageTemplateProvider) ??
      strings.defaultCustomTemplate();
  final controller = TextEditingController(text: current);

  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: isDark ? SyncroColors.darkSurface : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(
              Icons.edit_note_rounded,
              color: SyncroColors.amethystViolet,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.isPt
                    ? 'Template Personalizado'
                    : 'Custom Message Template',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.isPt
                    ? 'Toque em uma variável abaixo para inserir no texto:'
                    : 'Tap any placeholder chip below to insert it:',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in const [
                    '{name}',
                    '{category}',
                    '{date}',
                    '{time}',
                    '{visit}',
                    '{location}',
                    '{notes}',
                  ])
                    ActionChip(
                      label: Text(
                        tag,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        setState(() {
                          controller.text = '${controller.text} $tag';
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 4,
                decoration: InputDecoration(
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: Text(strings.cancelAction),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              ref.read(customMessageTemplateProvider.notifier).state =
                  text.isEmpty ? null : text;
              ref.read(activeMessageToneProvider.notifier).state =
                  MessageTone.custom;
              Navigator.of(dialogCtx).pop();
            },
            child: Text(strings.isPt ? 'Salvar Template' : 'Save Template'),
          ),
        ],
      ),
    ),
  );
}

class _AndroidExactAlarmHint extends StatefulWidget {
  final AppStrings strings;

  const _AndroidExactAlarmHint({required this.strings});

  @override
  State<_AndroidExactAlarmHint> createState() => _AndroidExactAlarmHintState();
}

class _AndroidExactAlarmHintState extends State<_AndroidExactAlarmHint>
    with WidgetsBindingObserver {
  late Future<bool> _exactAlarmFuture;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _exactAlarmFuture = LocalNotificationService.instance.canScheduleExactAlarms();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {
        _exactAlarmFuture =
            LocalNotificationService.instance.canScheduleExactAlarms();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _exactAlarmFuture,
      builder: (context, snapshot) {
        if (snapshot.data ?? true) return const SizedBox.shrink();
        final isPt = widget.strings.isPt;
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: SyncroColors.amberSuggested.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: SyncroColors.amberSuggested.withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.alarm_on_rounded,
                  size: 18,
                  color: SyncroColors.amberSuggested,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isPt
                        ? 'Permita alarmes exatos para lembretes no horário exato.'
                        : 'Enable exact alarms for on-time appointment reminders.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () async {
                    HapticFeedback.selectionClick();
                    await LocalNotificationService.instance
                        .openExactAlarmSettings();
                  },
                  child: Text(
                    isPt ? 'Configurar' : 'Enable',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: SyncroColors.amberSuggested,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
