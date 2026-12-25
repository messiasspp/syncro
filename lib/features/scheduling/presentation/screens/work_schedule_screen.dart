import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../domain/models/event_type.dart';
import '../../domain/models/work_schedule.dart';
import '../providers/scheduling_providers.dart';

/// Dedicated full-screen Work Schedule editor supporting presets, clear-all,
/// per-day toggles, multi-shift blocks (e.g. lunch breaks), copy shortcuts,
/// awake/active boundary hours, and a live 24-hour visual preview per day.
class WorkScheduleScreen extends ConsumerStatefulWidget {
  final WorkSchedule initialSchedule;

  const WorkScheduleScreen({
    super.key,
    required this.initialSchedule,
  });

  static Future<void> open(
    BuildContext context, {
    required WorkSchedule initialSchedule,
  }) {
    HapticFeedback.mediumImpact();
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => WorkScheduleScreen(initialSchedule: initialSchedule),
      ),
    );
  }

  @override
  ConsumerState<WorkScheduleScreen> createState() => _WorkScheduleScreenState();
}

class _WorkScheduleScreenState extends ConsumerState<WorkScheduleScreen> {
  static const List<int> _displayDaysOrder = [
    DateTime.sunday,
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
    DateTime.saturday,
  ];

  static const List<int> _weekdaysOnly = [
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
  ];

  late final Map<int, List<_ShiftDraft>> _shiftsByDay;
  late TimeOfDay _wakingTime;
  late TimeOfDay _sleepTime;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _shiftsByDay = {
      for (final day in _displayDaysOrder)
        day: widget.initialSchedule
            .windowsForWeekday(day)
            .map(
              (w) => _ShiftDraft(
                start: TimeOfDay(hour: w.startHour, minute: w.startMinute),
                end: TimeOfDay(hour: w.endHour, minute: w.endMinute),
              ),
            )
            .toList(),
    };
    _wakingTime = TimeOfDay(
      hour: widget.initialSchedule.wakingHour,
      minute: widget.initialSchedule.wakingMinute,
    );
    _sleepTime = TimeOfDay(
      hour: widget.initialSchedule.sleepHour,
      minute: widget.initialSchedule.sleepMinute,
    );
  }

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  String _formatTime(TimeOfDay t, bool use24Hour) {
    if (use24Hour) {
      return '${t.hour.toString().padLeft(2, '0')}:'
          '${t.minute.toString().padLeft(2, '0')}';
    }
    final period = t.hour >= 12 ? 'PM' : 'AM';
    final h12 = t.hour == 0 ? 12 : (t.hour > 12 ? t.hour - 12 : t.hour);
    return '$h12:${t.minute.toString().padLeft(2, '0')} $period';
  }

  WorkSchedule _buildScheduleDraft() {
    final windows = <DayTimeWindow>[];
    for (final day in _displayDaysOrder) {
      for (final shift in _shiftsByDay[day]!) {
        if (_toMinutes(shift.end) > _toMinutes(shift.start)) {
          windows.add(
            DayTimeWindow(
              dayOfWeek: day,
              startHour: shift.start.hour,
              startMinute: shift.start.minute,
              endHour: shift.end.hour,
              endMinute: shift.end.minute,
            ),
          );
        }
      }
    }
    return WorkSchedule.fromDayWindows(
      windows: windows,
      wakingHour: _wakingTime.hour,
      wakingMinute: _wakingTime.minute,
      sleepHour: _sleepTime.hour,
      sleepMinute: _sleepTime.minute,
    );
  }

  void _applyPreset({
    required Set<int> days,
    required List<_ShiftDraft> Function(int day) builder,
  }) {
    HapticFeedback.selectionClick();
    setState(() {
      for (final day in _displayDaysOrder) {
        _shiftsByDay[day] = days.contains(day) ? builder(day) : <_ShiftDraft>[];
      }
    });
  }

  void _clearAllDays() {
    HapticFeedback.mediumImpact();
    setState(() {
      for (final day in _displayDaysOrder) {
        _shiftsByDay[day] = <_ShiftDraft>[];
      }
    });
  }

  void _toggleDay(int day, bool enabled) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!enabled) {
        _shiftsByDay[day] = <_ShiftDraft>[];
      } else if (_shiftsByDay[day]!.isEmpty) {
        _shiftsByDay[day] = [
          const _ShiftDraft(
            start: TimeOfDay(hour: 8, minute: 0),
            end: TimeOfDay(hour: 18, minute: 0),
          ),
        ];
      }
    });
  }

  void _addShift(int day) {
    final current = _shiftsByDay[day]!;
    if (current.length >= 4) return;
    HapticFeedback.selectionClick();

    _ShiftDraft nextDraft;
    if (current.isEmpty) {
      nextDraft = const _ShiftDraft(
        start: TimeOfDay(hour: 8, minute: 0),
        end: TimeOfDay(hour: 18, minute: 0),
      );
    } else {
      final lastEndMin = _toMinutes(current.last.end);
      if (lastEndMin <= 13 * 60) {
        nextDraft = const _ShiftDraft(
          start: TimeOfDay(hour: 14, minute: 0),
          end: TimeOfDay(hour: 18, minute: 0),
        );
      } else if (lastEndMin + 60 < 23 * 60) {
        final startMin = lastEndMin + 60;
        final endMin = (startMin + 180).clamp(startMin + 30, 23 * 60 + 30);
        nextDraft = _ShiftDraft(
          start: TimeOfDay(hour: startMin ~/ 60, minute: startMin % 60),
          end: TimeOfDay(hour: endMin ~/ 60, minute: endMin % 60),
        );
      } else {
        nextDraft = const _ShiftDraft(
          start: TimeOfDay(hour: 8, minute: 0),
          end: TimeOfDay(hour: 12, minute: 0),
        );
      }
    }

    setState(() {
      _shiftsByDay[day]!.add(nextDraft);
    });
  }

  Future<void> _pickShiftTime({
    required int day,
    required int shiftIndex,
    required bool isStart,
    required AppStrings strings,
  }) async {
    final shift = _shiftsByDay[day]![shiftIndex];
    final initial = isStart ? shift.start : shift.end;
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          alwaysUse24HourFormat: strings.use24Hour,
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;

    final newStart = isStart ? picked : shift.start;
    final newEnd = isStart ? shift.end : picked;
    if (_toMinutes(newEnd) <= _toMinutes(newStart)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            strings.isPt
                ? 'O horário final deve ser após o inicial.'
                : 'End time must be after start time.',
          ),
        ),
      );
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _shiftsByDay[day]![shiftIndex] = _ShiftDraft(start: newStart, end: newEnd);
      _shiftsByDay[day]!.sort(
        (a, b) => _toMinutes(a.start).compareTo(_toMinutes(b.start)),
      );
    });
  }

  Future<void> _pickActiveWindowTime({
    required bool isStart,
    required AppStrings strings,
  }) async {
    final initial = isStart ? _wakingTime : _sleepTime;
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          alwaysUse24HourFormat: strings.use24Hour,
        ),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;

    final newWake = isStart ? picked : _wakingTime;
    final newSleep = isStart ? _sleepTime : picked;
    if (_toMinutes(newSleep) <= _toMinutes(newWake)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            strings.isPt
                ? 'O fim do dia ativo deve ser após o início.'
                : 'Active day end must be after start.',
          ),
        ),
      );
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _wakingTime = newWake;
      _sleepTime = newSleep;
    });
  }

  void _copyShiftsToDays(int sourceDay, Iterable<int> targetDays,
      AppStrings strings) {
    final source = _shiftsByDay[sourceDay]!;
    if (source.isEmpty) return;
    HapticFeedback.mediumImpact();
    setState(() {
      for (final d in targetDays) {
        if (d == sourceDay) continue;
        _shiftsByDay[d] = [
          for (final s in source) _ShiftDraft(start: s.start, end: s.end),
        ];
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          strings.isPt
              ? 'Turnos de ${strings.weekdayName(sourceDay)} aplicados!'
              : '${strings.weekdayName(sourceDay)} shifts applied!',
        ),
      ),
    );
  }

  Future<void> _saveAndClose(AppStrings strings) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    HapticFeedback.mediumImpact();
    final schedule = _buildScheduleDraft();
    await ref.read(schedulingRepositoryProvider).saveWorkSchedule(schedule);
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(
          strings.isPt
              ? 'Jornada de trabalho salva!'
              : 'Work schedule saved!',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final draft = _buildScheduleDraft();
    final activeDayCount = draft.effectiveWorkDays.length;
    final weeklyHours = draft.totalWeeklyWorkHours;
    final hoursStr = weeklyHours == weeklyHours.roundToDouble()
        ? '${weeklyHours.round()}h'
        : '${weeklyHours.toStringAsFixed(1)}h';

    final summaryText = activeDayCount == 0
        ? (strings.isPt ? 'Sem dias de trabalho' : 'No workdays')
        : (strings.isPt
            ? '$activeDayCount ${activeDayCount == 1 ? "dia" : "dias"} • $hoursStr/sem'
            : '$activeDayCount ${activeDayCount == 1 ? "day" : "days"} • $hoursStr/wk');

    return Scaffold(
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
                    .withValues(alpha: 0.78),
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.workScheduleSectionTitle,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              summaryText,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: activeDayCount == 0
                    ? SyncroColors.amberSuggested
                    : SyncroColors.clinicalEmerald,
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.layers_clear_rounded, size: 17),
            label: Text(
              strings.isPt ? 'Limpar' : 'Clear',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            style: TextButton.styleFrom(
              foregroundColor: SyncroColors.coralAlert,
            ),
            onPressed: activeDayCount == 0 ? null : _clearAllDays,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: AmbientMeshBackground(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.of(context).padding.top + kToolbarHeight + 14,
            16,
            24,
          ),
          children: [
                  // 1. Quick Presets & Clear All
                  GlassContainer(
                    padding: const EdgeInsets.all(16),
                    borderRadius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.bolt_rounded,
                              size: 19,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              strings.isPt
                                  ? 'Modelos Rápidos'
                                  : 'Quick Presets',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ActionChip(
                              avatar: const Icon(
                                Icons.work_outline_rounded,
                                size: 15,
                              ),
                              label: Text(
                                strings.isPt
                                    ? 'Seg–Sex 08–18'
                                    : 'Mon–Fri 08–18',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _applyPreset(
                                days: _weekdaysOnly.toSet(),
                                builder: (_) => [
                                  const _ShiftDraft(
                                    start: TimeOfDay(hour: 8, minute: 0),
                                    end: TimeOfDay(hour: 18, minute: 0),
                                  ),
                                ],
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.schedule_rounded,
                                size: 15,
                              ),
                              label: Text(
                                strings.isPt
                                    ? 'Seg–Sex 09–17'
                                    : 'Mon–Fri 09–17',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _applyPreset(
                                days: _weekdaysOnly.toSet(),
                                builder: (_) => [
                                  const _ShiftDraft(
                                    start: TimeOfDay(hour: 9, minute: 0),
                                    end: TimeOfDay(hour: 17, minute: 0),
                                  ),
                                ],
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.restaurant_rounded,
                                size: 15,
                              ),
                              label: Text(
                                strings.isPt
                                    ? 'Com Almoço (08–12, 14–18)'
                                    : 'Split w/ Lunch',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _applyPreset(
                                days: _weekdaysOnly.toSet(),
                                builder: (_) => [
                                  const _ShiftDraft(
                                    start: TimeOfDay(hour: 8, minute: 0),
                                    end: TimeOfDay(hour: 12, minute: 0),
                                  ),
                                  const _ShiftDraft(
                                    start: TimeOfDay(hour: 14, minute: 0),
                                    end: TimeOfDay(hour: 18, minute: 0),
                                  ),
                                ],
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.calendar_view_week_rounded,
                                size: 15,
                              ),
                              label: Text(
                                strings.isPt ? 'Seg–Sáb' : 'Mon–Sat',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () => _applyPreset(
                                days: {
                                  ..._weekdaysOnly,
                                  DateTime.saturday,
                                },
                                builder: (day) => day == DateTime.saturday
                                    ? [
                                        const _ShiftDraft(
                                          start: TimeOfDay(hour: 8, minute: 0),
                                          end: TimeOfDay(hour: 12, minute: 0),
                                        ),
                                      ]
                                    : [
                                        const _ShiftDraft(
                                          start: TimeOfDay(hour: 8, minute: 0),
                                          end: TimeOfDay(hour: 18, minute: 0),
                                        ),
                                      ],
                              ),
                            ),
                            ActionChip(
                              avatar: const Icon(
                                Icons.clear_all_rounded,
                                size: 15,
                                color: SyncroColors.coralAlert,
                              ),
                              label: Text(
                                strings.isPt ? 'Limpar Tudo' : 'Clear All',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: SyncroColors.coralAlert,
                                ),
                              ),
                              onPressed: _clearAllDays,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 2. Per-Day Schedule Editor (Sun -> Sat)
                  for (final day in _displayDaysOrder) ...[
                    _DayScheduleCard(
                      day: day,
                      dayName: strings.weekdayName(day),
                      shifts: _shiftsByDay[day]!,
                      wakingMinutes: _toMinutes(_wakingTime),
                      sleepMinutes: _toMinutes(_sleepTime),
                      strings: strings,
                      formatTime: (t) => _formatTime(t, strings.use24Hour),
                      onToggle: (enabled) => _toggleDay(day, enabled),
                      onPickStart: (idx) => _pickShiftTime(
                        day: day,
                        shiftIndex: idx,
                        isStart: true,
                        strings: strings,
                      ),
                      onPickEnd: (idx) => _pickShiftTime(
                        day: day,
                        shiftIndex: idx,
                        isStart: false,
                        strings: strings,
                      ),
                      onRemoveShift: (idx) {
                        HapticFeedback.selectionClick();
                        setState(() => _shiftsByDay[day]!.removeAt(idx));
                      },
                      onAddShift: () => _addShift(day),
                      onCopyToWeekdays: () =>
                          _copyShiftsToDays(day, _weekdaysOnly, strings),
                      onApplyToActive: () => _copyShiftsToDays(
                        day,
                        draft.effectiveWorkDays,
                        strings,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // 3. Active / Awake Window (Off-Work & Flexible Hours)
                  GlassContainer(
                    padding: const EdgeInsets.all(16),
                    borderRadius: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.bedtime_outlined,
                              size: 19,
                              color: SyncroColors.clinicalEmerald,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                strings.isPt
                                    ? 'Janela Ativa do Dia (Fora do Trabalho)'
                                    : 'Active Awake Window (Off-Work Hours)',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          strings.isPt
                              ? 'Define quando eventos pessoais ("Fora do Expediente" e "Flexível") podem ser sugeridos.'
                              : 'Bounds when "Outside Work Hours" and "Flexible" events may be suggested.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _TimePillButton(
                                icon: Icons.wb_sunny_outlined,
                                label: strings.isPt
                                    ? 'Início do Dia'
                                    : 'Day Start',
                                value: _formatTime(
                                  _wakingTime,
                                  strings.use24Hour,
                                ),
                                accentColor: SyncroColors.clinicalEmerald,
                                onTap: () => _pickActiveWindowTime(
                                  isStart: true,
                                  strings: strings,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _TimePillButton(
                                icon: Icons.nights_stay_outlined,
                                label: strings.isPt ? 'Fim do Dia' : 'Day End',
                                value: _formatTime(
                                  _sleepTime,
                                  strings.use24Hour,
                                ),
                                accentColor: SyncroColors.amethystViolet,
                                onTap: () => _pickActiveWindowTime(
                                  isStart: false,
                                  strings: strings,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
        ),
      ),
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: (isDark ? SyncroColors.darkSurface : Colors.white)
                  .withValues(alpha: 0.90),
              border: Border(
                top: BorderSide(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.10)
                      : SyncroColors.electricIndigo.withValues(alpha: 0.14),
                ),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          summaryText,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${strings.isPt ? "Ativo" : "Awake"}: '
                          '${_formatTime(_wakingTime, strings.use24Hour)} – '
                          '${_formatTime(_sleepTime, strings.use24Hour)}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      strings.isPt
                          ? 'Salvar Jornada'
                          : 'Save Work Schedule',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed:
                        _isSaving ? null : () => _saveAndClose(strings),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShiftDraft {
  final TimeOfDay start;
  final TimeOfDay end;

  const _ShiftDraft({
    required this.start,
    required this.end,
  });
}

class _DayScheduleCard extends StatelessWidget {
  final int day;
  final String dayName;
  final List<_ShiftDraft> shifts;
  final int wakingMinutes;
  final int sleepMinutes;
  final AppStrings strings;
  final String Function(TimeOfDay) formatTime;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onPickStart;
  final ValueChanged<int> onPickEnd;
  final ValueChanged<int> onRemoveShift;
  final VoidCallback onAddShift;
  final VoidCallback onCopyToWeekdays;
  final VoidCallback onApplyToActive;

  const _DayScheduleCard({
    required this.day,
    required this.dayName,
    required this.shifts,
    required this.wakingMinutes,
    required this.sleepMinutes,
    required this.strings,
    required this.formatTime,
    required this.onToggle,
    required this.onPickStart,
    required this.onPickEnd,
    required this.onRemoveShift,
    required this.onAddShift,
    required this.onCopyToWeekdays,
    required this.onApplyToActive,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = shifts.isNotEmpty;
    final primary = Theme.of(context).colorScheme.primary;

    var totalMinutes = 0;
    for (final s in shifts) {
      final diff = (s.end.hour * 60 + s.end.minute) -
          (s.start.hour * 60 + s.start.minute);
      if (diff > 0) totalMinutes += diff;
    }
    final hours = totalMinutes / 60.0;
    final hoursBadge = !isActive
        ? (strings.isPt ? 'Folga' : 'Day off')
        : (hours == hours.roundToDouble()
            ? '${hours.round()}h'
            : '${hours.toStringAsFixed(1)}h');

    return GlassContainer(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      borderRadius: 18,
      borderColor: isActive
          ? primary.withValues(alpha: 0.42)
          : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Text(
                      dayName,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: isActive
                            ? null
                            : Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.color
                                ?.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: (isActive
                                ? primary
                                : SyncroColors.clinicalEmerald)
                            .withValues(alpha: 0.14),
                      ),
                      child: Text(
                        hoursBadge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: isActive
                              ? primary
                              : SyncroColors.clinicalEmerald,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: isActive,
                onChanged: onToggle,
              ),
            ],
          ),
          const SizedBox(height: 6),
          _DayTimelineBar(
            shifts: shifts,
            wakingMinutes: wakingMinutes,
            sleepMinutes: sleepMinutes,
          ),
          if (isActive) ...[
            const SizedBox(height: 10),
            for (var i = 0; i < shifts.length; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == shifts.length - 1 ? 6 : 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _TimeChip(
                        value: formatTime(shifts[i].start),
                        onTap: () => onPickStart(i),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: Theme.of(context).textTheme.bodySmall?.color,
                      ),
                    ),
                    Expanded(
                      child: _TimeChip(
                        value: formatTime(shifts[i].end),
                        onTap: () => onPickEnd(i),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: strings.isPt ? 'Remover turno' : 'Remove shift',
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: SyncroColors.coralAlert,
                      ),
                      onPressed: () => onRemoveShift(i),
                    ),
                  ],
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (shifts.length < 4)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: Text(
                      strings.isPt ? 'Adicionar turno' : 'Add shift',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: onAddShift,
                  ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.copy_all_rounded, size: 15),
                  label: Text(
                    strings.isPt ? 'Copiar p/ Seg–Sex' : 'Copy to weekdays',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: onCopyToWeekdays,
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.done_all_rounded, size: 15),
                  label: Text(
                    strings.isPt ? 'Aplicar aos ativos' : 'Apply to active',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: onApplyToActive,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DayTimelineBar extends StatelessWidget {
  final List<_ShiftDraft> shifts;
  final int wakingMinutes;
  final int sleepMinutes;

  const _DayTimelineBar({
    required this.shifts,
    required this.wakingMinutes,
    required this.sleepMinutes,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    const totalDay = 24 * 60.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final wakeLeft = (wakingMinutes.clamp(0, 1440) / totalDay) * w;
        final wakeRight = (sleepMinutes.clamp(0, 1440) / totalDay) * w;
        final wakeWidth = (wakeRight - wakeLeft).clamp(0.0, w);

        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 7,
            width: w,
            child: Stack(
              children: [
                // Sleep / night background
                Container(
                  color: (isDark ? Colors.white : Colors.black)
                      .withValues(alpha: 0.08),
                ),
                // Awake off-work baseline
                if (wakeWidth > 0)
                  Positioned(
                    left: wakeLeft,
                    width: wakeWidth,
                    top: 0,
                    bottom: 0,
                    child: Container(
                      color: SyncroColors.clinicalEmerald.withValues(alpha: 0.25),
                    ),
                  ),
                // Work shift blocks
                for (final shift in shifts)
                  if ((shift.end.hour * 60 + shift.end.minute) >
                      (shift.start.hour * 60 + shift.start.minute))
                    Positioned(
                      left: ((shift.start.hour * 60 + shift.start.minute) /
                              totalDay) *
                          w,
                      width: (((shift.end.hour * 60 + shift.end.minute) -
                                  (shift.start.hour * 60 +
                                      shift.start.minute)) /
                              totalDay) *
                          w,
                      top: 0,
                      bottom: 0,
                      child: Container(color: primary),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TimeChip extends StatelessWidget {
  final String value;
  final VoidCallback onTap;

  const _TimeChip({
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
          border: Border.all(
            color:
                Theme.of(context).colorScheme.primary.withValues(alpha: 0.28),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.access_time_rounded,
              size: 14,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimePillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color accentColor;
  final VoidCallback onTap;

  const _TimePillButton({
    required this.icon,
    required this.label,
    required this.value,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: accentColor.withValues(alpha: 0.10),
          border: Border.all(color: accentColor.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: accentColor),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                      color: accentColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
