import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../../../core/widgets/windowed_pager.dart';
import '../../domain/models/appointment.dart';
import '../../domain/models/conflict_report.dart';
import '../../domain/models/entity.dart';
import '../../domain/models/event_type.dart';
import '../providers/scheduling_providers.dart';
import '../widgets/appointment_detail_sheet.dart';
import '../widgets/confirmation_sheet.dart';
import '../widgets/conflict_resolution_sheet.dart';

enum AgendaViewMode {
  timeline,
  month,
  week,
}

/// Tab 1: Redesigned Glassmorphic Agenda & Interactive Timeline View.
class AgendaScreen extends ConsumerStatefulWidget {
  const AgendaScreen({super.key});

  @override
  ConsumerState<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends ConsumerState<AgendaScreen> {
  AgendaViewMode _viewMode = AgendaViewMode.timeline;
  DateTime _focusedDate = DateTime(2026, 10, 19);
  String? _selectedEventTypeId;
  AppointmentStatus? _selectedStatusFilter;
  DateTime? _selectedDateFilter;
  bool _userHasManuallyPaged = false;
  DateTime? _lastAutoPageTime;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  /// Windowed lazy loading over day groups: 7 days per page, at most 21
  /// days mounted at once (older days are trimmed from the top).
  final WindowedPager _pager = WindowedPager(pageSize: 7, maxWindow: 21);

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid || Platform.isIOS) {
      final now = DateTime.now();
      _focusedDate = DateTime(now.year, now.month, now.day);
    }
    _pager.attach(() {
      if (mounted) {
        setState(() {
          _userHasManuallyPaged = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pager.detach();
    super.dispose();
  }

  DateTime _startOfWeek(DateTime date) {
    return DateTime(date.year, date.month, date.day)
        .subtract(Duration(days: date.weekday % 7));
  }

  DateTime _endOfWeek(DateTime date) {
    return _startOfWeek(date).add(
      const Duration(days: 6, hours: 23, minutes: 59, seconds: 59),
    );
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Applies a filter change and restarts the window anchored at Today.
  void _applyFilter(VoidCallback change) {
    setState(() {
      change();
      _userHasManuallyPaged = false;
      _pager.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final eventTypesAsync = ref.watch(eventTypesStreamProvider);
    final entitiesAsync = ref.watch(entitiesStreamProvider);
    final appointmentsAsync = ref.watch(appointmentsStreamProvider);

    final eventTypes = eventTypesAsync.valueOrNull ?? const <EventType>[];
    final entities = entitiesAsync.valueOrNull ?? const <Entity>[];
    final internalAppointments =
        appointmentsAsync.valueOrNull ?? const <Appointment>[];
    final externalEvents =
        ref.watch(externalCalendarEventsProvider).valueOrNull ?? const [];
    final externalCalendars =
        ref.watch(externalCalendarsFutureProvider).valueOrNull ?? const [];

    final eventTypeById = <String, EventType>{
      for (final et in eventTypes) et.id: et,
      for (final cal in externalCalendars)
        '__ext_cal_${cal.id}__': EventType(
          id: '__ext_cal_${cal.id}__',
          name: cal.name,
          colorHex: cal.colorHex,
          minDuration: const Duration(minutes: 30),
          maxDuration: const Duration(minutes: 60),
        ),
    };
    final entityById = {for (final e in entities) e.id: e};
    final conflicts =
        ref.watch(calendarConflictsProvider).valueOrNull ?? const <String, ConflictReport>{};

    final externalAsAppointments = <Appointment>[
      for (final evt in externalEvents)
        Appointment(
          id: 'ext_${evt.calendarId}_${evt.externalEventId ?? evt.timeRange.start.millisecondsSinceEpoch}',
          entityId: evt.title,
          eventTypeId: '__ext_cal_${evt.calendarId}__',
          timeRange: evt.timeRange,
          status: AppointmentStatus.confirmed,
          externalCalendarEventId: evt.externalEventId ?? 'google_cal',
          location: evt.location,
        ),
    ];

    final allAppointments = <Appointment>[
      ...internalAppointments,
      ...externalAsAppointments,
    ]..sort((a, b) => a.timeRange.compareTo(b.timeRange));

    final filteredByStatus = _selectedStatusFilter == null
        ? allAppointments
        : allAppointments
            .where((a) => a.status == _selectedStatusFilter)
            .toList();

    final filteredByType = _selectedEventTypeId == null
        ? filteredByStatus
        : filteredByStatus
            .where((a) => a.eventTypeId == _selectedEventTypeId)
            .toList();

    final trimmedQuery = _searchQuery.trim().toLowerCase();
    final filteredBySearch = trimmedQuery.isEmpty
        ? filteredByType
        : filteredByType.where((apt) {
            final entity = entityById[apt.entityId];
            final et = eventTypeById[apt.eventTypeId];
            final title = (entity?.name ?? apt.entityId).toLowerCase();
            final phone = (entity?.phone ?? '').toLowerCase();
            final email = (entity?.email ?? '').toLowerCase();
            final etName = (et?.name ?? '').toLowerCase();
            final etCode = (et?.effectiveCode ?? '').toLowerCase();
            final location = (apt.location ?? '').toLowerCase();
            final notes = (apt.notes ?? '').toLowerCase();
            return title.contains(trimmedQuery) ||
                phone.contains(trimmedQuery) ||
                email.contains(trimmedQuery) ||
                etName.contains(trimmedQuery) ||
                etCode.contains(trimmedQuery) ||
                location.contains(trimmedQuery) ||
                notes.contains(trimmedQuery);
          }).toList();

    // Distinct calendar dates for the interactive horizontal date ribbon,
    // with up to 3 category dot colors per date precomputed in one pass.
    final distinctDates = <DateTime>[];
    final dotSetsByDate = <DateTime, Set<Color>>{};
    for (final apt in filteredBySearch) {
      final d = DateTime(
        apt.timeRange.start.year,
        apt.timeRange.start.month,
        apt.timeRange.start.day,
      );
      final dots = dotSetsByDate.putIfAbsent(d, () {
        distinctDates.add(d);
        return <Color>{};
      });
      if (dots.length < 3) {
        dots.add(
          parseHexColor(eventTypeById[apt.eventTypeId]?.colorHex ?? '#6366F1'),
        );
      }
    }
    final dotsByDate = {
      for (final e in dotSetsByDate.entries) e.key: e.value.toList(),
    };

    final filtered = switch (_viewMode) {
      AgendaViewMode.timeline => _selectedDateFilter == null
          ? filteredBySearch
          : filteredBySearch
              .where((apt) =>
                  _isSameDay(apt.timeRange.start, _selectedDateFilter!))
              .toList(),
      AgendaViewMode.month => _selectedDateFilter != null
          ? filteredBySearch
              .where((apt) =>
                  _isSameDay(apt.timeRange.start, _selectedDateFilter!))
              .toList()
          : filteredBySearch.where((apt) {
              final s = apt.timeRange.start;
              return s.year == _focusedDate.year &&
                  s.month == _focusedDate.month;
            }).toList(),
      AgendaViewMode.week => _selectedDateFilter != null
          ? filteredBySearch
              .where((apt) =>
                  _isSameDay(apt.timeRange.start, _selectedDateFilter!))
              .toList()
          : filteredBySearch.where((apt) {
              final s = apt.timeRange.start;
              final start = _startOfWeek(_focusedDate);
              final end = _endOfWeek(_focusedDate);
              return !s.isBefore(start) && !s.isAfter(end);
            }).toList(),
    };

    final confirmedCount = allAppointments
        .where((a) => a.status == AppointmentStatus.confirmed)
        .length;
    final suggestedCount = allAppointments
        .where((a) => a.status == AppointmentStatus.suggested)
        .length;

    // Group filtered appointments by date header
    final grouped = <DateTime, List<Appointment>>{};
    for (final apt in filtered) {
      final dayKey = DateTime(
        apt.timeRange.start.year,
        apt.timeRange.start.month,
        apt.timeRange.start.day,
      );
      grouped.putIfAbsent(dayKey, () => []).add(apt);
    }
    final sortedDays = grouped.keys.toList()..sort();

    // Anchor Agenda on Today (or the nearest upcoming day with events)
    final anchorDay = DateTime(
      _focusedDate.year,
      _focusedDate.month,
      _focusedDate.day,
    );
    var todayIndex = sortedDays.indexWhere((d) => !d.isBefore(anchorDay));
    if (todayIndex == -1 && sortedDays.isNotEmpty) {
      todayIndex = sortedDays.length - 1;
    }
    if (!_userHasManuallyPaged && sortedDays.isNotEmpty) {
      _pager.jumpToIndex(todayIndex, sortedDays.length);
    }

    final upcomingRibbonDates =
        distinctDates.where((d) => !d.isBefore(anchorDay)).toList();
    final ribbonDates = upcomingRibbonDates.isNotEmpty
        ? upcomingRibbonDates
        : distinctDates;

    // Windowed slice of day groups currently mounted.
    final totalDays = sortedDays.length;
    final windowStart = _pager.visibleStart(totalDays);
    final windowEnd = _pager.visibleEnd(totalDays);
    final windowCount = windowEnd - windowStart;
    final hasEarlier = _pager.hasEarlier && windowStart > 0;
    final leading = hasEarlier ? 1 : 0;

    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight + 12;

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(calendarConflictsProvider);
        ref.invalidate(appointmentsStreamProvider);
        ref.invalidate(externalCalendarsFutureProvider);
        ref.invalidate(externalCalendarEventsProvider);
        await ref.read(calendarConflictsProvider.future);
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis != Axis.vertical) return false;
          final now = DateTime.now();
          if (_lastAutoPageTime != null &&
              now.difference(_lastAutoPageTime!).inMilliseconds < 400) {
            return false;
          }
          if (notification is ScrollUpdateNotification &&
              notification.metrics.maxScrollExtent > 0 &&
              notification.metrics.pixels >=
                  notification.metrics.maxScrollExtent - 100 &&
              _pager.hasMore(totalDays)) {
            _lastAutoPageTime = now;
            final scrollCtx = notification.context;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_pager.hasMore(totalDays)) return;
              final targetCtx =
                  (scrollCtx != null && scrollCtx.mounted) ? scrollCtx : context;
              _userHasManuallyPaged = true;
              _pager.loadMore(targetCtx, totalDays, setState);
            });
          }
          return false;
        },
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, topPadding, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 0. Live External Conflict Alert Banner
                  if (conflicts.isNotEmpty) ...[
                    StaggeredReveal(
                      index: 0,
                      child: GestureDetector(
                        onTap: () {
                          final firstConflict = conflicts.values.first;
                          ConflictResolutionSheet.show(
                            context,
                            conflict: firstConflict,
                            entity:
                                entityById[firstConflict.appointment.entityId],
                            eventType: eventTypeById[
                                firstConflict.appointment.eventTypeId],
                            strings: strings,
                          );
                        },
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color:
                                SyncroColors.coralAlert.withValues(alpha: 0.16),
                            border: Border.all(
                              color: SyncroColors.coralAlert
                                  .withValues(alpha: 0.65),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: SyncroColors.coralAlert
                                    .withValues(alpha: 0.20),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: SyncroColors.coralAlert
                                      .withValues(alpha: 0.22),
                                ),
                                child: const Icon(
                                  Icons.warning_amber_rounded,
                                  color: SyncroColors.coralAlert,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      strings.isPt
                                          ? 'Conflito de Agenda Detectado!'
                                          : 'Calendar Conflict Detected!',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                        color: SyncroColors.coralAlert,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      strings.isPt
                                          ? '${conflicts.length} evento(s) colidindo: "${conflicts.values.first.conflictingEvent.title}". Toque para resolver.'
                                          : '${conflicts.length} collision(s): "${conflicts.values.first.conflictingEvent.title}". Tap to auto-resolve.',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w500,
                                        color: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.color,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.auto_fix_high_rounded,
                                color: SyncroColors.coralAlert,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],

                  // 1. Bento Summary Metric Row (interactive status filters)
                Row(
                  children: [
                    Expanded(
                      child: _BentoStatCard(
                        label: strings.totalAppointmentsLabel,
                        count: allAppointments.length,
                        total: allAppointments.isEmpty
                            ? 1
                            : allAppointments.length,
                        icon: Icons.calendar_month_rounded,
                        accentColor: SyncroColors.electricIndigo,
                        isSelected: _selectedStatusFilter == null,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _applyFilter(() {
                            _selectedStatusFilter = null;
                            _selectedDateFilter = null;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _BentoStatCard(
                        label: strings.confirmedLabel,
                        count: confirmedCount,
                        total: allAppointments.isEmpty
                            ? 1
                            : allAppointments.length,
                        icon: Icons.verified_rounded,
                        accentColor: SyncroColors.clinicalEmerald,
                        isSelected:
                            _selectedStatusFilter == AppointmentStatus.confirmed,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _applyFilter(() {
                            _selectedStatusFilter = _selectedStatusFilter ==
                                    AppointmentStatus.confirmed
                                ? null
                                : AppointmentStatus.confirmed;
                            _selectedDateFilter = null;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _BentoStatCard(
                        label: strings.suggestedLabel,
                        count: suggestedCount,
                        total: allAppointments.isEmpty
                            ? 1
                            : allAppointments.length,
                        icon: Icons.auto_awesome_rounded,
                        accentColor: SyncroColors.amberSuggested,
                        isSelected:
                            _selectedStatusFilter == AppointmentStatus.suggested,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _applyFilter(() {
                            _selectedStatusFilter = _selectedStatusFilter ==
                                    AppointmentStatus.suggested
                                ? null
                                : AppointmentStatus.suggested;
                            _selectedDateFilter = null;
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // 2. View Mode Selector (Timeline, Month Grid, Week Matrix)
                _ViewModeSegmentedSelector(
                  currentMode: _viewMode,
                  onModeChanged: (mode) => _applyFilter(() {
                    _viewMode = mode;
                    _selectedDateFilter = null;
                  }),
                  strings: strings,
                ),
                const SizedBox(height: 10),

                // Instant Search Bar
                TextField(
                  controller: _searchCtrl,
                  onChanged: (val) => _applyFilter(() {
                    _searchQuery = val;
                    _selectedDateFilter = null;
                  }),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              _applyFilter(() {
                                _searchQuery = '';
                                _selectedDateFilter = null;
                              });
                            },
                          )
                        : null,
                    hintText: strings.isPt
                        ? 'Buscar evento, pessoa, local ou nota...'
                        : 'Search event, person, location, or note...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                if (trimmedQuery.isNotEmpty ||
                    _selectedEventTypeId != null ||
                    _selectedStatusFilter != null ||
                    _selectedDateFilter != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.isPt
                              ? '${filtered.length} de ${allAppointments.length} compromissos'
                              : '${filtered.length} of ${allAppointments.length} events',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        icon:
                            const Icon(Icons.filter_alt_off_rounded, size: 15),
                        label: Text(
                          strings.isPt ? 'Limpar filtros' : 'Clear filters',
                        ),
                        onPressed: () {
                          _searchCtrl.clear();
                          _applyFilter(() {
                            _searchQuery = '';
                            _selectedEventTypeId = null;
                            _selectedStatusFilter = null;
                            _selectedDateFilter = null;
                          });
                        },
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),

                // 3. Category Filter Strip
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      _CategoryGlassPill(
                        label: strings.allFilter,
                        isSelected: _selectedEventTypeId == null,
                        dotColor: SyncroColors.electricIndigo,
                        onTap: () => _applyFilter(() {
                          _selectedEventTypeId = null;
                          _selectedDateFilter = null;
                        }),
                      ),
                      for (final et in eventTypes) ...[
                        const SizedBox(width: 8),
                        _CategoryGlassPill(
                          label: et.name,
                          isSelected: _selectedEventTypeId == et.id,
                          dotColor: parseHexColor(et.colorHex),
                          onTap: () => _applyFilter(() {
                            _selectedEventTypeId =
                                _selectedEventTypeId == et.id ? null : et.id;
                            _selectedDateFilter = null;
                          }),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 4. Interactive Presentation: Timeline Ribbon, Month Matrix, or Week Matrix
                switch (_viewMode) {
                  AgendaViewMode.timeline => ribbonDates.isNotEmpty
                      ? SizedBox(
                          height: 66,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            itemCount: ribbonDates.length + 1,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, idx) {
                              if (idx == 0) {
                                final isAllSelected =
                                    _selectedDateFilter == null;
                                return _DateRibbonChip(
                                  topText: strings.isPt ? 'VER' : 'VIEW',
                                  middleText: strings.isPt ? 'Tudo' : 'All',
                                  bottomText: '${filteredBySearch.length}',
                                  isSelected: isAllSelected,
                                  dotColors: const [
                                    SyncroColors.electricIndigo,
                                    SyncroColors.clinicalEmerald,
                                  ],
                                  onTap: () => _applyFilter(
                                      () => _selectedDateFilter = null),
                                );
                              }
                              final date = ribbonDates[idx - 1];
                              final isSelected = _selectedDateFilter != null &&
                                  _selectedDateFilter!.year == date.year &&
                                  _selectedDateFilter!.month == date.month &&
                                  _selectedDateFilter!.day == date.day;
                              final dots = dotsByDate[date] ?? const <Color>[];

                              return _DateRibbonChip(
                                topText: strings
                                    .weekdayName(date.weekday, short: true)
                                    .toUpperCase(),
                                middleText: '${date.day}',
                                bottomText:
                                    strings.monthName(date.month, short: true),
                                isSelected: isSelected,
                                dotColors: dots,
                                onTap: () => _applyFilter(() {
                                  _selectedDateFilter =
                                      isSelected ? null : date;
                                }),
                              );
                            },
                          ),
                        )
                      : const SizedBox.shrink(),
                  AgendaViewMode.month => _GlassMonthCalendarMatrix(
                      focusedMonth: _focusedDate,
                      selectedDate: _selectedDateFilter,
                      dotsByDate: dotsByDate,
                      strings: strings,
                      onDateSelected: (date) {
                        _applyFilter(() {
                          if (_selectedDateFilter != null &&
                              _isSameDay(_selectedDateFilter!, date)) {
                            _selectedDateFilter = null;
                          } else {
                            _selectedDateFilter = date;
                          }
                        });
                      },
                      onMonthChanged: (newMonth) {
                        _applyFilter(() {
                          _focusedDate = newMonth;
                          _selectedDateFilter = null;
                        });
                      },
                      onTodayTap: () {
                        final now = DateTime.now();
                        final today = DateTime(now.year, now.month, now.day);
                        _applyFilter(() {
                          _focusedDate = today;
                          _selectedDateFilter = today;
                        });
                      },
                    ),
                  AgendaViewMode.week => _GlassWeekMatrix(
                      focusedDate: _focusedDate,
                      selectedDate: _selectedDateFilter,
                      dotsByDate: dotsByDate,
                      appointments: filteredByType,
                      strings: strings,
                      onDateSelected: (date) {
                        _applyFilter(() {
                          if (_selectedDateFilter != null &&
                              _isSameDay(_selectedDateFilter!, date)) {
                            _selectedDateFilter = null;
                          } else {
                            _selectedDateFilter = date;
                          }
                        });
                      },
                      onWeekChanged: (newDate) {
                        _applyFilter(() {
                          _focusedDate = newDate;
                          _selectedDateFilter = null;
                        });
                      },
                      onCurrentWeekTap: () {
                        final now = DateTime.now();
                        final today = DateTime(now.year, now.month, now.day);
                        _applyFilter(() {
                          _focusedDate = today;
                          _selectedDateFilter = today;
                        });
                      },
                    ),
                },

                // Active Day Filter Chip (when a specific day is clicked)
                if (_selectedDateFilter != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 5.5,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primary
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.event_available_rounded,
                                size: 14,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                strings
                                    .formatDateHeader(_selectedDateFilter!),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color:
                                      Theme.of(context).colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: () => _applyFilter(
                                    () => _selectedDateFilter = null),
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: 0.2),
                                  ),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 13,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_userHasManuallyPaged &&
                    windowStart != todayIndex &&
                    sortedDays.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ActionChip(
                      avatar: Icon(
                        Icons.today_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      label: Text(
                        strings.isPt ? 'Ir para Hoje' : 'Jump to Today',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _userHasManuallyPaged = false;
                          _pager.jumpToIndex(todayIndex, totalDays);
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 4. Connected Timeline Spine & Appointment Cards
        if (sortedDays.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _selectedDateFilter != null
                          ? Icons.event_available_rounded
                          : Icons.event_busy_rounded,
                      size: 46,
                      color: Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      _selectedDateFilter != null
                          ? strings.noAppointmentsForSelectedDay
                          : strings.noAppointmentsFound,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    if (_selectedDateFilter != null ||
                        _selectedStatusFilter != null) ...[
                      const SizedBox(height: 14),
                      FilledButton.tonalIcon(
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(strings.clearFilter),
                        onPressed: () => _applyFilter(() {
                          _selectedDateFilter = null;
                          _selectedStatusFilter = null;
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  // [Show earlier] • windowed day groups • [Load more footer]
                  if (hasEarlier && index == 0) {
                    return PagerShowEarlierButton(
                      label: strings.showEarlierLabel(windowStart),
                      onTap: (ctx) {
                        _userHasManuallyPaged = true;
                        _pager.loadEarlier(ctx, setState);
                      },
                    );
                  }
                  final local = index - leading;
                  if (local == windowCount) {
                    return PagerFooter(
                      hasMore: _pager.hasMore(totalDays),
                      loadMoreLabel:
                          strings.loadMoreLabel(_pager.remaining(totalDays)),
                      rangeLabel: strings.windowRangeLabel(
                        windowStart + 1,
                        windowEnd,
                        totalDays,
                      ),
                      endLabel: strings.endOfListLabel,
                      onLoadMore: (ctx) {
                        _userHasManuallyPaged = true;
                        _pager.loadMore(ctx, totalDays, setState);
                      },
                    );
                  }
                  final globalIndex = windowStart + local;
                  final day = sortedDays[globalIndex];
                  final dayAppointments = grouped[day]!;
                  return _pager.measure(
                    globalIndex,
                    StaggeredReveal(
                      index: globalIndex % _pager.pageSize,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.5),
                                        blurRadius: 8,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  strings.formatDateHeader(day),
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.2,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                ),
                                if (_isSameDay(day, anchorDay)) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Text(
                                      strings.isPt ? 'HOJE' : 'TODAY',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.5,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (int i = 0; i < dayAppointments.length; i++)
                              _TimelineAppointmentRow(
                                appointment: dayAppointments[i],
                                entity: entityById[dayAppointments[i].entityId],
                                eventType: eventTypeById[
                                    dayAppointments[i].eventTypeId],
                                conflict: conflicts[dayAppointments[i].id],
                                strings: strings,
                                isLastInDay: i == dayAppointments.length - 1,
                                onConfirm: () async {
                                  HapticFeedback.mediumImpact();
                                  final confirmed = dayAppointments[i].copyWith(
                                    status: AppointmentStatus.confirmed,
                                  );
                                  await ref
                                      .read(schedulingRepositoryProvider)
                                      .upsertAppointment(confirmed);
                                  await ref
                                      .read(calendarSyncServiceProvider)
                                      .pushAppointmentToCalendar(confirmed);
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                childCount: leading + windowCount + 1,
                findChildIndexCallback: (key) => _pager.findChildIndex(
                  key,
                  leading: leading,
                  total: totalDays,
                ),
              ),
            ),
          ),
      ],
    ),
    ),
  );
  }
}

class _BentoStatCard extends StatelessWidget {
  final String label;
  final int count;
  final int total;
  final IconData icon;
  final Color accentColor;
  final bool isSelected;
  final VoidCallback onTap;

  const _BentoStatCard({
    required this.label,
    required this.count,
    required this.total,
    required this.icon,
    required this.accentColor,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ratio = (count / total).clamp(0.0, 1.0);
    final selectedTint = Color.alphaBlend(
      accentColor.withValues(alpha: isDark ? 0.24 : 0.14),
      isDark ? SyncroColors.darkSurface : SyncroColors.lightSurface,
    );

    return AnimatedScaleTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: accentColor.withValues(alpha: isDark ? 0.28 : 0.18),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ]
              : const [],
        ),
        child: GlassContainer(
          borderRadius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          tintColor: isSelected ? selectedTint : null,
          borderColor: isSelected
              ? accentColor.withValues(alpha: 0.90)
              : accentColor.withValues(alpha: 0.24),
          child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 15, color: accentColor),
              ),
              const Spacer(),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: count.toDouble()),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutCubic,
                builder: (context, val, _) {
                  return Text(
                    '${val.round()}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: accentColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio,
              minHeight: 3.5,
              color: accentColor,
              backgroundColor: accentColor.withValues(alpha: 0.14),
            ),
          ),
        ],
      ),
        ),
      ),
    );
  }
}

class _CategoryGlassPill extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color dotColor;
  final VoidCallback onTap;

  const _CategoryGlassPill({
    required this.label,
    required this.isSelected,
    required this.dotColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedScaleTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: isSelected
              ? dotColor.withValues(alpha: isDark ? 0.26 : 0.16)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.75)),
          border: Border.all(
            color: isSelected
                ? dotColor.withValues(alpha: 0.75)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08)),
            width: isSelected ? 1.4 : 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateRibbonChip extends StatelessWidget {
  final String topText;
  final String middleText;
  final String bottomText;
  final bool isSelected;
  final List<Color> dotColors;
  final VoidCallback onTap;

  const _DateRibbonChip({
    required this.topText,
    required this.middleText,
    required this.bottomText,
    required this.isSelected,
    required this.dotColors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;

    return AnimatedScaleTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 58,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: isSelected
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    primary,
                    SyncroColors.amethystViolet,
                  ],
                )
              : null,
          color: isSelected
              ? null
              : (isDark
                  ? SyncroColors.darkSurface.withValues(alpha: 0.72)
                  : Colors.white.withValues(alpha: 0.80)),
          border: Border.all(
            color: isSelected
                ? Colors.white.withValues(alpha: 0.35)
                : (isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.black.withValues(alpha: 0.06)),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              topText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.85)
                    : Theme.of(context).textTheme.bodySmall?.color,
              ),
            ),
            const SizedBox(height: 1),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                middleText,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  color: isSelected ? Colors.white : null,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final c in dotColors)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? Colors.white : c,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showExternalCalendarEventModal(
  BuildContext context, {
  required Appointment appointment,
  required String calendarName,
  required AppStrings strings,
}) async {
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Row(
        children: [
          const Icon(
            Icons.event_note_rounded,
            color: SyncroColors.electricIndigo,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              strings.isPt
                  ? 'Evento do Google Calendar'
                  : 'Google Calendar Event',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            appointment.entityId,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$calendarName • ${strings.formatDateHeader(appointment.timeRange.start)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            strings.formatTimeRange(appointment.timeRange),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 12),
          Text(
            strings.isPt
                ? 'Este evento pertence a um calendário externo. Deseja abrir o Google Calendar para visualizar ou editar?'
                : 'This event belongs to an external calendar. Would you like to open Google Calendar to view or edit it?',
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(strings.cancelAction),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.open_in_new_rounded, size: 17),
          label: Text(
            strings.isPt
                ? 'Abrir no Google Calendar'
                : 'Open in Google Calendar',
          ),
          onPressed: () async {
            Navigator.of(ctx).pop();
            final startMs = appointment.timeRange.start.millisecondsSinceEpoch;
            final androidUri =
                Uri.parse('content://com.android.calendar/time/$startMs');
            final s = appointment.timeRange.start;
            final webUri = Uri.parse(
              'https://calendar.google.com/calendar/r/day/${s.year}/${s.month}/${s.day}',
            );
            try {
              final launched = await launchUrl(
                androidUri,
                mode: LaunchMode.externalApplication,
              );
              if (!launched) {
                await launchUrl(webUri, mode: LaunchMode.externalApplication);
              }
            } catch (_) {
              await launchUrl(webUri, mode: LaunchMode.externalApplication);
            }
          },
        ),
      ],
    ),
  );
}

class _TimelineAppointmentRow extends StatelessWidget {
  final Appointment appointment;
  final Entity? entity;
  final EventType? eventType;
  final ConflictReport? conflict;
  final AppStrings strings;
  final bool isLastInDay;
  final VoidCallback onConfirm;

  const _TimelineAppointmentRow({
    required this.appointment,
    required this.entity,
    required this.eventType,
    this.conflict,
    required this.strings,
    required this.isLastInDay,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final categoryColor = parseHexColor(eventType?.colorHex ?? '#6366F1');
    final isExternal = appointment.id.startsWith('ext_');
    final isSuggested = appointment.status == AppointmentStatus.suggested;
    final participantName = entity?.name ?? appointment.entityId;
    final categoryName = eventType?.name ?? appointment.eventTypeId;
    final visitNum =
        appointment.visitIndex != null ? appointment.visitIndex! + 1 : null;

    Widget cardContent = GlassContainer(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      borderRadius: 18,
      borderColor: conflict != null
          ? SyncroColors.coralAlert.withValues(alpha: 0.70)
          : categoryColor.withValues(alpha: isSuggested ? 0.50 : 0.30),
      onTap: () {
        if (isExternal) {
          _showExternalCalendarEventModal(
            context,
            appointment: appointment,
            calendarName: categoryName,
            strings: strings,
          );
          return;
        }
        if (conflict != null) {
          ConflictResolutionSheet.show(
            context,
            conflict: conflict!,
            entity: entity,
            eventType: eventType,
            strings: strings,
          );
        } else {
          AppointmentDetailSheet.show(
            context,
            appointment: appointment,
            entity: entity,
            eventType: eventType,
            strings: strings,
          );
        }
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 4.5,
            height: 54,
            decoration: BoxDecoration(
              color: categoryColor,
              borderRadius: BorderRadius.circular(4),
              boxShadow: [
                BoxShadow(
                  color: categoryColor.withValues(alpha: 0.55),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (eventType != null &&
                        !eventType!.id.startsWith('__ext_cal_')) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: categoryColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: categoryColor.withValues(alpha: 0.34),
                          ),
                        ),
                        child: Text(
                          eventType!.effectiveCode,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: categoryColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Expanded(
                      child: Text(
                        participantName,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                      ),
                    ),
                    if (visitNum != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: categoryColor.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: categoryColor.withValues(alpha: 0.40),
                          ),
                        ),
                        child: Text(
                          strings.isPt
                              ? 'Visita #$visitNum'
                              : 'Visit #$visitNum',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: categoryColor,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$categoryName • ${strings.formatTimeRange(appointment.timeRange)} '
                  '(${appointment.timeRange.duration.inMinutes}m)',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                ),
                if (appointment.location != null &&
                    appointment.location!.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 13,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          appointment.location!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (appointment.notes != null &&
                    appointment.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1.5),
                        child: Icon(
                          Icons.notes_rounded,
                          size: 13,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant
                              .withValues(alpha: 0.8),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          appointment.notes!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 11.5,
                                    fontStyle: FontStyle.italic,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant
                                        .withValues(alpha: 0.9),
                                  ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _StatusBadge(
                      status: appointment.status,
                      strings: strings,
                    ),
                    if (conflict != null)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => ConflictResolutionSheet.show(
                          context,
                          conflict: conflict!,
                          entity: entity,
                          eventType: eventType,
                          strings: strings,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color:
                                SyncroColors.coralAlert.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: SyncroColors.coralAlert
                                  .withValues(alpha: 0.50),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 13,
                                color: SyncroColors.coralAlert,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                strings.isPt
                                    ? 'Conflito! Resolver'
                                    : 'Collision! Resolve',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: SyncroColors.coralAlert,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (appointment.externalCalendarEventId != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.cloud_done_rounded,
                            size: 13,
                            color: SyncroColors.clinicalEmerald,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            strings.syncedBadge,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: SyncroColors.clinicalEmerald,
                            ),
                          ),
                        ],
                      ),
                    if (isSuggested)
                      Text(
                        strings.swipeToConfirmHint,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontStyle: FontStyle.italic,
                          color: SyncroColors.amberSuggested,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Column(
            children: [
              if (conflict != null)
                IconButton.filledTonal(
                  tooltip: strings.resolveConflictAction,
                  style: IconButton.styleFrom(
                    backgroundColor:
                        SyncroColors.coralAlert.withValues(alpha: 0.20),
                    foregroundColor: SyncroColors.coralAlert,
                  ),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                  onPressed: () => ConflictResolutionSheet.show(
                    context,
                    conflict: conflict!,
                    entity: entity,
                    eventType: eventType,
                    strings: strings,
                  ),
                ),
              if (isSuggested)
                IconButton.filledTonal(
                  tooltip: strings.confirmAction,
                  icon: const Icon(Icons.check_rounded, size: 18),
                  onPressed: onConfirm,
                ),
              if (isExternal)
                IconButton(
                  tooltip: strings.isPt
                      ? 'Abrir no Google Calendar'
                      : 'Open in Google Calendar',
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  onPressed: () => _showExternalCalendarEventModal(
                    context,
                    appointment: appointment,
                    calendarName: categoryName,
                    strings: strings,
                  ),
                )
              else ...[
                IconButton(
                  tooltip: strings.editAppointmentAction,
                  icon: const Icon(Icons.edit_calendar_rounded, size: 18),
                  onPressed: () => AppointmentDetailSheet.show(
                    context,
                    appointment: appointment,
                    entity: entity,
                    eventType: eventType,
                    strings: strings,
                  ),
                ),
                IconButton(
                  tooltip: strings.shareAction,
                  icon: const Icon(Icons.share_outlined, size: 18),
                  onPressed: () => ConfirmationSheet.show(
                    context,
                    appointment: appointment,
                    entity: entity,
                    eventType: eventType,
                    strings: strings,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    // Interactive Swipe:
    // - External events: tap opens Google Calendar modal (no swipe dismissal).
    // - Suggested events: Swipe Right = Confirm, Swipe Left = Edit.
    // - Confirmed/Completed/Cancelled events: Swipe Left = Edit only (no slide confirmation).
    if (!isExternal) {
      cardContent = Dismissible(
        key: ValueKey('swipe_${appointment.id}'),
        direction: isSuggested
            ? DismissDirection.horizontal
            : DismissDirection.endToStart,
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.startToEnd && isSuggested) {
            HapticFeedback.mediumImpact();
            onConfirm();
          } else if (direction == DismissDirection.endToStart) {
            HapticFeedback.mediumImpact();
            AppointmentDetailSheet.show(
              context,
              appointment: appointment,
              entity: entity,
              eventType: eventType,
              strings: strings,
            );
          }
          return false;
        },
        background: isSuggested
            ? Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(
                    colors: [
                      SyncroColors.clinicalEmerald.withValues(alpha: 0.85),
                      SyncroColors.electricIndigo.withValues(alpha: 0.65),
                    ],
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_rounded, color: Colors.white),
                    const SizedBox(width: 8),
                    Text(
                      strings.confirmAction,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              )
            : const SizedBox.shrink(),
        secondaryBackground: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          alignment: Alignment.centerRight,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              colors: [
                SyncroColors.amethystViolet.withValues(alpha: 0.70),
                SyncroColors.electricIndigo.withValues(alpha: 0.85),
              ],
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                strings.editAppointmentAction,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.edit_calendar_rounded, color: Colors.white),
            ],
          ),
        ),
        child: cardContent,
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left timeline spine column
          SizedBox(
            width: 50,
            child: Column(
              children: [
                const SizedBox(height: 14),
                Text(
                  strings.formatTime(appointment.timeRange.start),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: isLastInDay
                      ? const SizedBox.shrink()
                      : Container(
                          width: 1.5,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                categoryColor.withValues(alpha: 0.55),
                                categoryColor.withValues(alpha: 0.10),
                              ],
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Expanded(child: cardContent),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final AppointmentStatus status;
  final AppStrings strings;

  const _StatusBadge({
    required this.status,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      AppointmentStatus.confirmed => (
          strings.confirmedLabel,
          SyncroColors.clinicalEmerald
        ),
      AppointmentStatus.suggested => (
          strings.suggestedLabel,
          SyncroColors.amberSuggested
        ),
      AppointmentStatus.completed => (strings.completedLabel, Colors.blue),
      AppointmentStatus.cancelled => (
          strings.cancelledLabel,
          SyncroColors.coralAlert
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

/// Glassmorphic 3-way view switcher (Timeline, Month Grid, Week Matrix)
class _ViewModeSegmentedSelector extends StatelessWidget {
  final AgendaViewMode currentMode;
  final ValueChanged<AgendaViewMode> onModeChanged;
  final AppStrings strings;

  const _ViewModeSegmentedSelector({
    required this.currentMode,
    required this.onModeChanged,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      borderRadius: 22,
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          Expanded(
            child: _ViewSegmentItem(
              icon: Icons.view_timeline_rounded,
              label: strings.viewTimeline,
              isSelected: currentMode == AgendaViewMode.timeline,
              onTap: () => onModeChanged(AgendaViewMode.timeline),
            ),
          ),
          Expanded(
            child: _ViewSegmentItem(
              icon: Icons.calendar_view_month_rounded,
              label: strings.viewMonth,
              isSelected: currentMode == AgendaViewMode.month,
              onTap: () => onModeChanged(AgendaViewMode.month),
            ),
          ),
          Expanded(
            child: _ViewSegmentItem(
              icon: Icons.view_week_rounded,
              label: strings.viewWeek,
              isSelected: currentMode == AgendaViewMode.week,
              onTap: () => onModeChanged(AgendaViewMode.week),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewSegmentItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _ViewSegmentItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: isSelected
              ? LinearGradient(
                  colors: [
                    primary,
                    SyncroColors.amethystViolet,
                  ],
                )
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 15,
              color: isSelected ? Colors.white : null,
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? Colors.white : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive Glassmorphic Month Grid with Category Indicator Micro-Dots
class _GlassMonthCalendarMatrix extends StatelessWidget {
  final DateTime focusedMonth;
  final DateTime? selectedDate;
  final Map<DateTime, List<Color>> dotsByDate;
  final AppStrings strings;
  final ValueChanged<DateTime> onDateSelected;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onTodayTap;

  const _GlassMonthCalendarMatrix({
    required this.focusedMonth,
    required this.selectedDate,
    required this.dotsByDate,
    required this.strings,
    required this.onDateSelected,
    required this.onMonthChanged,
    required this.onTodayTap,
  });

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final now = DateTime.now();

    final firstOfMonth = DateTime(focusedMonth.year, focusedMonth.month, 1);
    final offsetDays = firstOfMonth.weekday % 7;
    final calendarStart = firstOfMonth.subtract(Duration(days: offsetDays));
    final allDays =
        List.generate(42, (i) => calendarStart.add(Duration(days: i)));

    final weekdayLabels = [
      DateTime.sunday,
      DateTime.monday,
      DateTime.tuesday,
      DateTime.wednesday,
      DateTime.thursday,
      DateTime.friday,
      DateTime.saturday,
    ].map((w) => strings.weekdayName(w, short: true).toUpperCase()).toList();

    return GlassContainer(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        children: [
          // Month Header Bar
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left_rounded, size: 22),
                onPressed: () => onMonthChanged(
                  DateTime(focusedMonth.year, focusedMonth.month - 1, 1),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '${strings.monthName(focusedMonth.month)} ${focusedMonth.year}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right_rounded, size: 22),
                onPressed: () => onMonthChanged(
                  DateTime(focusedMonth.year, focusedMonth.month + 1, 1),
                ),
              ),
              const Spacer(),
              AnimatedScaleTap(
                onTap: onTodayTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: primary.withValues(alpha: 0.32),
                    ),
                  ),
                  child: Text(
                    strings.todayButton,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Weekday Labels Row
          Row(
            children: [
              for (final label in weekdayLabels)
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.color
                            ?.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // 6 x 7 Calendar Grid
          Column(
            children: [
              for (int row = 0; row < 6; row++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      for (int col = 0; col < 7; col++) ...[
                        Builder(
                          builder: (context) {
                            final cellDate = allDays[row * 7 + col];
                            final isCurrentMonth =
                                cellDate.month == focusedMonth.month;
                            final isSelected = selectedDate != null &&
                                _isSameDay(selectedDate!, cellDate);
                            final isToday = _isSameDay(now, cellDate);

                            final normKey = DateTime(
                              cellDate.year,
                              cellDate.month,
                              cellDate.day,
                            );
                            final dots = dotsByDate[normKey] ?? const <Color>[];

                            return Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  onDateSelected(cellDate);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 1.5,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 4.5,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(11),
                                    gradient: isSelected
                                        ? LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [
                                              primary,
                                              SyncroColors.amethystViolet,
                                            ],
                                          )
                                        : null,
                                    border: isToday && !isSelected
                                        ? Border.all(
                                            color:
                                                SyncroColors.clinicalEmerald,
                                            width: 1.4,
                                          )
                                        : null,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${cellDate.day}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: isSelected || isToday
                                              ? FontWeight.w900
                                              : FontWeight.w600,
                                          color: isSelected
                                              ? Colors.white
                                              : (isCurrentMonth
                                                  ? null
                                                  : Theme.of(context)
                                                      .textTheme
                                                      .bodySmall
                                                      ?.color
                                                      ?.withValues(
                                                        alpha: 0.28,
                                                      )),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      SizedBox(
                                        height: 4,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            for (final dot in dots.take(3))
                                              Container(
                                                width: 3.5,
                                                height: 3.5,
                                                margin:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 0.8,
                                                ),
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: isSelected
                                                      ? Colors.white
                                                      : dot,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Interactive Glassmorphic Week Matrix View (7 Responsive Columns with Event Breakdown)
class _GlassWeekMatrix extends StatelessWidget {
  final DateTime focusedDate;
  final DateTime? selectedDate;
  final Map<DateTime, List<Color>> dotsByDate;
  final List<Appointment> appointments;
  final AppStrings strings;
  final ValueChanged<DateTime> onDateSelected;
  final ValueChanged<DateTime> onWeekChanged;
  final VoidCallback onCurrentWeekTap;

  const _GlassWeekMatrix({
    required this.focusedDate,
    required this.selectedDate,
    required this.dotsByDate,
    required this.appointments,
    required this.strings,
    required this.onDateSelected,
    required this.onWeekChanged,
    required this.onCurrentWeekTap,
  });

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  DateTime _startOfWeek(DateTime date) {
    return DateTime(date.year, date.month, date.day)
        .subtract(Duration(days: date.weekday % 7));
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final now = DateTime.now();

    final weekStart = _startOfWeek(focusedDate);
    final weekEnd = weekStart.add(const Duration(days: 6));
    final weekDays = List.generate(7, (i) => weekStart.add(Duration(days: i)));

    final rangeText = strings.isPt
        ? '${weekStart.day} ${strings.monthName(weekStart.month, short: true)} – '
            '${weekEnd.day} ${strings.monthName(weekEnd.month, short: true)} ${weekEnd.year}'
        : '${weekStart.day} ${strings.monthName(weekStart.month, short: true)} – '
            '${weekEnd.day} ${strings.monthName(weekEnd.month, short: true)} ${weekEnd.year}';

    return GlassContainer(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        children: [
          // Week Header Bar
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left_rounded, size: 22),
                onPressed: () => onWeekChanged(
                  focusedDate.subtract(const Duration(days: 7)),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                rangeText,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.2,
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_right_rounded, size: 22),
                onPressed: () => onWeekChanged(
                  focusedDate.add(const Duration(days: 7)),
                ),
              ),
              const Spacer(),
              AnimatedScaleTap(
                onTap: onCurrentWeekTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4.5,
                  ),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: primary.withValues(alpha: 0.32),
                    ),
                  ),
                  child: Text(
                    strings.todayButton,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 7 Interactive Day Cards Row
          Row(
            children: [
              for (final day in weekDays)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final isSelected = selectedDate != null &&
                          _isSameDay(selectedDate!, day);
                      final isToday = _isSameDay(now, day);
                      final normKey = DateTime(day.year, day.month, day.day);
                      final dots = dotsByDate[normKey] ?? const <Color>[];

                      final dayAptsCount = appointments
                          .where((a) => _isSameDay(a.timeRange.start, day))
                          .length;

                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onDateSelected(day);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(
                            vertical: 8,
                            horizontal: 2,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            gradient: isSelected
                                ? LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      primary,
                                      SyncroColors.amethystViolet,
                                    ],
                                  )
                                : null,
                            color: isSelected
                                ? null
                                : (Theme.of(context).brightness ==
                                        Brightness.dark
                                    ? SyncroColors.darkSurface
                                        .withValues(alpha: 0.5)
                                    : Colors.white.withValues(alpha: 0.6)),
                            border: Border.all(
                              color: isSelected
                                  ? Colors.white.withValues(alpha: 0.5)
                                  : (isToday
                                      ? SyncroColors.clinicalEmerald
                                      : Colors.white.withValues(alpha: 0.08)),
                              width: isToday && !isSelected ? 1.4 : 1.0,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                strings
                                    .weekdayName(day.weekday, short: true)
                                    .toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: isSelected
                                      ? Colors.white.withValues(alpha: 0.85)
                                      : Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.color
                                          ?.withValues(alpha: 0.6),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${day.day}',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                  color: isSelected ? Colors.white : null,
                                ),
                              ),
                              const SizedBox(height: 5),
                              if (dayAptsCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? Colors.white.withValues(alpha: 0.22)
                                        : primary.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '$dayAptsCount',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      color: isSelected
                                          ? Colors.white
                                          : primary,
                                    ),
                                  ),
                                )
                              else
                                const SizedBox(height: 15),
                              const SizedBox(height: 4),
                              SizedBox(
                                height: 3.5,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (final dot in dots.take(3))
                                      Container(
                                        width: 3.5,
                                        height: 3.5,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 0.6,
                                        ),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isSelected
                                              ? Colors.white
                                              : dot,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
