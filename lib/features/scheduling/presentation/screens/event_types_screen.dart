import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../../../core/widgets/windowed_pager.dart';
import '../../domain/models/event_type.dart';
import '../../domain/models/external_calendar.dart';
import '../providers/scheduling_providers.dart';
import '../widgets/confirmation_sheet.dart';
import '../widgets/group_form_sheet.dart';

/// Tab 2: Glassmorphic Event Types & Rule Engine Management Screen.
class EventTypesScreen extends ConsumerStatefulWidget {
  const EventTypesScreen({super.key});

  @override
  ConsumerState<EventTypesScreen> createState() => _EventTypesScreenState();

  static Future<void> showCreateEventTypeDialog(
    BuildContext context,
    WidgetRef ref,
    AppStrings strings,
  ) =>
      _showCreateEventTypeDialog(context, ref, strings);
}

class _EventTypesScreenState extends ConsumerState<EventTypesScreen> {
  /// 10 cards per page, at most 30 mounted at once.
  final WindowedPager _pager = WindowedPager(pageSize: 10, maxWindow: 30);

  @override
  void initState() {
    super.initState();
    _pager.attach(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _pager.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final eventTypesAsync = ref.watch(eventTypesStreamProvider);
    final eventTypes = eventTypesAsync.valueOrNull ?? const <EventType>[];
    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight + 14;

    final total = eventTypes.length;
    final windowStart = _pager.visibleStart(total);
    final windowEnd = _pager.visibleEnd(total);
    final windowCount = windowEnd - windowStart;
    final hasEarlier = _pager.hasEarlier && windowStart > 0;
    // Slot 0 = section header, slot 1 = optional "Show earlier".
    final leading = 1 + (hasEarlier ? 1 : 0);

    return ListView.builder(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, topPadding, 16, 155),
      itemCount: leading + windowCount + 1,
      findChildIndexCallback: (key) =>
          _pager.findChildIndex(key, leading: leading, total: total),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              strings.eventTypesHeader,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
            ),
          );
        }
        if (hasEarlier && index == 1) {
          return PagerShowEarlierButton(
            label: strings.showEarlierLabel(windowStart),
            onTap: (ctx) => _pager.loadEarlier(ctx, setState),
          );
        }
        final local = index - leading;
        if (local == windowCount) {
          if (total == 0) {
            return GlassContainer(
              padding: const EdgeInsets.all(24),
              borderRadius: 22,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.category_outlined,
                    size: 44,
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.65),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    strings.isPt ? 'Nenhum grupo ainda' : 'No groups yet',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    strings.isPt
                        ? 'Crie um grupo para definir horários, duração e regras de agendamento.'
                        : 'Create a group to define allowed hours, duration, and scheduling rules.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(strings.newEventTypeButton),
                    onPressed: () => GroupFormSheet.show(context),
                  ),
                ],
              ),
            );
          }
          return PagerFooter(
            hasMore: _pager.hasMore(total),
            loadMoreLabel: strings.loadMoreLabel(_pager.remaining(total)),
            rangeLabel:
                strings.windowRangeLabel(windowStart + 1, windowEnd, total),
            endLabel: strings.endOfListLabel,
            onLoadMore: (ctx) => _pager.loadMore(ctx, total, setState),
          );
        }
        final globalIndex = windowStart + local;
        return _pager.measure(
          globalIndex,
          StaggeredReveal(
            index: globalIndex % _pager.pageSize,
            child: _EventTypeGlassCard(
              eventType: eventTypes[globalIndex],
              strings: strings,
            ),
          ),
        );
      },
    );
  }
}

Future<void> _showCreateEventTypeDialog(
  BuildContext context,
  WidgetRef ref,
  AppStrings strings, {
  EventType? existing,
}) {
  return GroupFormSheet.show(context, existing: existing);
}

class _EventTypeGlassCard extends ConsumerWidget {
  final EventType eventType;
  final AppStrings strings;

  const _EventTypeGlassCard({
    required this.eventType,
    required this.strings,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = parseHexColor(eventType.colorHex);
    final constraintLabel = switch (eventType.workHoursConstraint) {
      WorkHoursConstraint.workHoursOnly => strings.workHoursOnlyLabel,
      WorkHoursConstraint.outsideWorkHours => strings.outsideWorkHoursLabel,
      WorkHoursConstraint.bothFlexible => strings.bothFlexibleLabel,
    };

    final modeLabel = eventType.schedulingMode == SchedulingMode.instantAuto
        ? strings.instantAutoLabel
        : strings.suggestTopRankedLabel;

    final minM = eventType.minDuration.inMinutes;
    final maxM = eventType.maxDuration.inMinutes;
    final durText = minM == maxM ? '$minM min' : '$minM–$maxM min';

    final preB = eventType.bufferBefore.inMinutes;
    final postB = eventType.bufferAfter.inMinutes;
    final bufText =
        (preB == 0 && postB == 0) ? 'None' : '${preB}m pre / ${postB}m post';

    return GlassContainer(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      borderRadius: 20,
      borderColor: color.withValues(alpha: 0.42),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.65),
                      blurRadius: 10,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: () => _showCreateEventTypeDialog(
                  context,
                  ref,
                  strings,
                  existing: eventType,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: color.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    eventType.effectiveCode,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                      color: color,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  eventType.name,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: color.withValues(alpha: 0.38)),
                ),
                child: Text(
                  constraintLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.isPt
                    ? 'Editar Grupo / Código'
                    : 'Edit Group / Code',
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: () => _showCreateEventTypeDialog(
                  context,
                  ref,
                  strings,
                  existing: eventType,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.isPt ? 'Excluir Grupo' : 'Delete Group',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: SyncroColors.coralAlert,
                ),
                onPressed: () => _confirmDeleteEventType(
                  context,
                  ref,
                  eventType: eventType,
                  strings: strings,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              _GlassRulePill(
                icon: Icons.timer_outlined,
                label: strings.durationLabel,
                value: durText,
                accentColor: color,
              ),
              _GlassRulePill(
                icon: Icons.shield_outlined,
                label: strings.buffersLabel,
                value: bufText,
                accentColor: color,
              ),
              _GlassRulePill(
                icon: Icons.bolt_outlined,
                label: 'Mode',
                value: modeLabel,
                accentColor: color,
              ),
            ],
          ),
          if (eventType.allowedTimeWindows.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              strings.allowedWindowsLabel,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            for (final w in eventType.allowedTimeWindows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _DayWindowTimelineBar(
                  window: w,
                  strings: strings,
                  color: color,
                ),
              ),
          ],
          const Divider(height: 22),
          Builder(
            builder: (context) {
              final calendars = ref
                      .watch(externalCalendarsFutureProvider)
                      .valueOrNull ??
                  const <ExternalCalendar>[];
              final mappedCal = calendars
                  .where((c) => c.id == eventType.calendarMappingId)
                  .firstOrNull;
              final mappingSummary = eventType.calendarMappingId != null
                  ? (mappedCal != null
                      ? '${mappedCal.name} (${mappedCal.accountName ?? "Local"})'
                      : '${strings.subCalendarProvisioned} (${eventType.calendarMappingId})')
                  : strings.subCalendarPending;

              return Row(
                children: [
                  Icon(
                    eventType.calendarMappingId != null
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_queue_rounded,
                    size: 17,
                    color: eventType.calendarMappingId != null
                        ? SyncroColors.clinicalEmerald
                        : Colors.grey,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      mappingSummary,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: eventType.calendarMappingId != null
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                    ),
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.alt_route_rounded, size: 16),
                    label: Text(
                      strings.isPt ? 'Rotear Conta' : 'Route Account',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => _showCalendarRoutingDialog(
                      context,
                      ref,
                      eventType: eventType,
                      calendars: calendars,
                      strings: strings,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

Future<void> _confirmDeleteEventType(
  BuildContext context,
  WidgetRef ref, {
  required EventType eventType,
  required AppStrings strings,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        strings.isPt
            ? 'Excluir "${eventType.name}"?'
            : 'Delete "${eventType.name}"?',
      ),
      content: Text(
        strings.isPt
            ? 'Isso removerá este Grupo e todos os agendamentos vinculados a ele do Syncro e do Google Calendar.'
            : 'This will remove this Group and all its scheduled appointments from Syncro and Google Calendar.',
      ),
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
          child: Text(strings.isPt ? 'Excluir' : 'Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  final repo = ref.read(schedulingRepositoryProvider);
  final syncSvc = ref.read(calendarSyncServiceProvider);
  final allApts = await repo.getAllAppointments();
  for (final apt in allApts) {
    if (apt.eventTypeId == eventType.id) {
      await syncSvc.deleteAppointmentFromCalendar(apt);
    }
  }
  await repo.deleteEventType(eventType.id);
  ref.invalidate(externalCalendarEventsProvider);
  ref.invalidate(calendarConflictsProvider);
}

Future<void> _showCalendarRoutingDialog(
  BuildContext context,
  WidgetRef ref, {
  required EventType eventType,
  required List<ExternalCalendar> calendars,
  required AppStrings strings,
}) async {
  final writableCalendars = calendars
      .where((c) =>
          !c.isReadOnly &&
          c.accountName != 'Syncro' &&
          c.accountName != 'Syncro Local' &&
          !c.name.startsWith('Syncro —'))
      .toList();

  final calendarsByAccount = <String, List<ExternalCalendar>>{};
  for (final cal in writableCalendars) {
    final accountKey =
        (cal.accountName != null && cal.accountName!.trim().isNotEmpty)
            ? cal.accountName!.trim()
            : (strings.isPt ? 'Calendário Local' : 'Local Calendar');
    calendarsByAccount.putIfAbsent(accountKey, () => []).add(cal);
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(
          children: [
            const Icon(
              Icons.alt_route_rounded,
              color: SyncroColors.electricIndigo,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                strings.isPt
                    ? 'Rotear Conta & Calendário • ${eventType.name}'
                    : 'Route Account & Calendar • ${eventType.name}',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.isPt
                      ? 'Por padrão todo grupo salva no calendário "Syncro". Escolha abaixo uma conta e calendário específicos:'
                      : 'By default all groups sync to the "Syncro" calendar. Pick any specific account and calendar below:',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                // Quick action: Use Default "Syncro" calendar
                ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  tileColor: SyncroColors.electricIndigo.withValues(alpha: 0.12),
                  leading: const Icon(
                    Icons.cloud_done_rounded,
                    color: SyncroColors.electricIndigo,
                  ),
                  title: Text(
                    strings.isPt
                        ? 'Usar Calendário Padrão "Syncro"'
                        : 'Use Default "Syncro" Calendar',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  subtitle: Text(
                    strings.isPt
                        ? 'Salva os eventos de "${eventType.name}" no calendário principal do Syncro'
                        : 'Routes "${eventType.name}" events to the default Syncro calendar',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onTap: () async {
                    final defaultId = await ref
                        .read(calendarSyncServiceProvider)
                        .ensureDefaultSyncroCalendar();
                    if (defaultId != null) {
                      await ref
                          .read(schedulingRepositoryProvider)
                          .upsertEventType(
                            eventType.copyWith(calendarMappingId: defaultId),
                          );
                    }
                    ref.invalidate(externalCalendarsFutureProvider);
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            strings.isPt
                                ? '"${eventType.name}" roteado para o calendário padrão Syncro!'
                                : 'Routed "${eventType.name}" to default Syncro calendar!',
                          ),
                        ),
                      );
                    }
                  },
                ),
                const Divider(height: 20),
                if (calendarsByAccount.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      strings.isPt
                          ? 'Nenhum calendário gravável encontrado no momento.'
                          : 'No writable calendars found yet.',
                      style: const TextStyle(fontSize: 12),
                    ),
                  )
                else
                  for (final entry in calendarsByAccount.entries) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.account_circle_rounded,
                            size: 16,
                            color: SyncroColors.clinicalEmerald,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              entry.key,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                                color: SyncroColors.clinicalEmerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final cal in entry.value)
                      ListTile(
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: Icon(
                          cal.id == eventType.calendarMappingId
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: cal.id == eventType.calendarMappingId
                              ? SyncroColors.clinicalEmerald
                              : Colors.grey,
                          size: 20,
                        ),
                        title: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: parseHexColor(cal.colorHex),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                cal.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (cal.name.trim().toLowerCase() == 'syncro')
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  color: SyncroColors.electricIndigo
                                      .withValues(alpha: 0.16),
                                ),
                                child: Text(
                                  strings.isPt ? 'PADRÃO' : 'DEFAULT',
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: SyncroColors.electricIndigo,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        onTap: () async {
                          final updated =
                              eventType.copyWith(calendarMappingId: cal.id);
                          await ref
                              .read(schedulingRepositoryProvider)
                              .upsertEventType(updated);
                          ref.invalidate(externalCalendarsFutureProvider);
                          if (ctx.mounted) {
                            Navigator.of(ctx).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  strings.isPt
                                      ? '"${eventType.name}" roteado para ${entry.key} • ${cal.name}!'
                                      : 'Routed "${eventType.name}" to ${entry.key} • ${cal.name}!',
                                ),
                              ),
                            );
                          }
                        },
                      ),
                  ],
                const Divider(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.create_new_folder_rounded, size: 17),
                    label: Text(
                      strings.isPt
                          ? '+ Criar Calendário Exclusivo (${eventType.name})'
                          : '+ Create Dedicated Calendar (${eventType.name})',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    onPressed: () async {
                      try {
                        final createdId = await ref
                            .read(calendarClientProvider)
                            .createDedicatedCalendar(
                              name: eventType.name,
                              colorHex: eventType.colorHex,
                            );
                        await ref
                            .read(schedulingRepositoryProvider)
                            .upsertEventType(
                              eventType.copyWith(calendarMappingId: createdId),
                            );
                        ref.invalidate(externalCalendarsFutureProvider);
                        if (ctx.mounted) {
                          Navigator.of(ctx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                strings.isPt
                                    ? 'Calendário "${eventType.name}" criado e vinculado!'
                                    : 'Created & linked dedicated "${eventType.name}" calendar!',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.toString())),
                          );
                        }
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(strings.cancelAction),
          ),
        ],
      );
    },
  );
}

/// Visual 24-hour bar showing where a [DayTimeWindow] sits within the day.
class _DayWindowTimelineBar extends StatelessWidget {
  final DayTimeWindow window;
  final AppStrings strings;
  final Color color;

  const _DayWindowTimelineBar({
    required this.window,
    required this.strings,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final startFrac =
        ((window.startHour * 60 + window.startMinute) / 1440.0).clamp(0.0, 1.0);
    final endFrac =
        ((window.endHour * 60 + window.endMinute) / 1440.0).clamp(0.0, 1.0);
    final widthFrac = (endFrac - startFrac).clamp(0.05, 1.0);

    return Row(
      children: [
        SizedBox(
          width: 42,
          child: Text(
            strings.weekdayName(window.dayOfWeek, short: true),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(6),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final totalW = constraints.maxWidth;
                return Stack(
                  children: [
                    Positioned(
                      left: totalW * startFrac,
                      width: totalW * widthFrac,
                      top: 0,
                      bottom: 0,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          gradient: LinearGradient(
                            colors: [
                              color,
                              color.withValues(alpha: 0.7),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '${window.startHour.toString().padLeft(2, '0')}:${window.startMinute.toString().padLeft(2, '0')}–'
          '${window.endHour.toString().padLeft(2, '0')}:${window.endMinute.toString().padLeft(2, '0')}',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _GlassRulePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accentColor;

  const _GlassRulePill({
    required this.icon,
    required this.label,
    required this.value,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accentColor.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: accentColor),
          const SizedBox(width: 5),
          Text(
            '$label: ',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      ),
    );
  }
}
