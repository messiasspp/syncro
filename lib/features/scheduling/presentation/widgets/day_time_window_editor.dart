import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../domain/models/event_type.dart';

/// Interactive editor allowing the user to add or remove [DayTimeWindow] blocks
/// inline inside Group and People frosted glass sheets.
class DayTimeWindowEditor extends StatefulWidget {
  final List<DayTimeWindow> windows;
  final ValueChanged<List<DayTimeWindow>> onChanged;
  final AppStrings strings;
  final String title;
  final Color accentColor;

  const DayTimeWindowEditor({
    super.key,
    required this.windows,
    required this.onChanged,
    required this.strings,
    required this.title,
    this.accentColor = SyncroColors.electricIndigo,
  });

  @override
  State<DayTimeWindowEditor> createState() => _DayTimeWindowEditorState();
}

class _DayTimeWindowEditorState extends State<DayTimeWindowEditor> {
  static const List<int> _orderedDays = [
    DateTime.sunday,
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
    DateTime.saturday,
  ];

  static const List<int> _weekdays = [
    DateTime.monday,
    DateTime.tuesday,
    DateTime.wednesday,
    DateTime.thursday,
    DateTime.friday,
  ];

  static const List<int> _weekend = [
    DateTime.saturday,
    DateTime.sunday,
  ];

  bool _isAdding = false;
  final Set<int> _selectedDays = {DateTime.monday};
  TimeOfDay _startTime = const TimeOfDay(hour: 9, minute: 0);
  TimeOfDay _endTime = const TimeOfDay(hour: 12, minute: 0);

  int get _startMinutes => _startTime.hour * 60 + _startTime.minute;
  int get _endMinutes => _endTime.hour * 60 + _endTime.minute;

  String _formatTime(TimeOfDay t) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  TimeOfDay _timeFromMinutes(int totalMinutes) {
    final clamped = totalMinutes.clamp(0, 23 * 60 + 59);
    return TimeOfDay(hour: clamped ~/ 60, minute: clamped % 60);
  }

  Future<void> _pickStartTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _startTime,
    );
    if (picked == null || !mounted) return;
    final rawStart = picked.hour * 60 + picked.minute;
    final safeStart = math.min(rawStart, 23 * 60 + 45);
    setState(() {
      _startTime = _timeFromMinutes(safeStart);
      if (_endMinutes <= safeStart) {
        _endTime = _timeFromMinutes(math.min(safeStart + 60, 23 * 60 + 59));
      }
    });
  }

  Future<void> _pickEndTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _endTime,
    );
    if (picked == null || !mounted) return;
    final rawEnd = picked.hour * 60 + picked.minute;
    final safeEnd = rawEnd <= _startMinutes
        ? math.min(_startMinutes + 30, 23 * 60 + 59)
        : rawEnd;
    setState(() {
      _endTime = _timeFromMinutes(safeEnd);
    });
  }

  void _applyShiftPreset(int startHour, int endHour) {
    HapticFeedback.selectionClick();
    setState(() {
      _startTime = TimeOfDay(hour: startHour, minute: 0);
      _endTime = TimeOfDay(hour: endHour, minute: 0);
    });
  }

  void _commitSelectedWindows() {
    if (_selectedDays.isEmpty) return;
    final candidates = [
      for (final day in _selectedDays)
        DayTimeWindow(
          dayOfWeek: day,
          startHour: _startTime.hour,
          startMinute: _startTime.minute,
          endHour: _endTime.hour,
          endMinute: _endTime.minute,
        ),
    ];

    final merged = List<DayTimeWindow>.from(widget.windows);
    for (final c in candidates) {
      if (!merged.contains(c)) {
        merged.add(c);
      }
    }
    merged.sort((a, b) {
      final dayCmp = a.dayOfWeek.compareTo(b.dayOfWeek);
      if (dayCmp != 0) return dayCmp;
      final startCmp =
          (a.startHour * 60 + a.startMinute).compareTo(b.startHour * 60 + b.startMinute);
      if (startCmp != 0) return startCmp;
      return (a.endHour * 60 + a.endMinute).compareTo(b.endHour * 60 + b.endMinute);
    });

    HapticFeedback.selectionClick();
    setState(() => _isAdding = false);
    widget.onChanged(merged);
  }

  bool _matchesDaySet(List<int> target) =>
      _selectedDays.length == target.length &&
      target.every(_selectedDays.contains);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = widget.accentColor;
    final onSurfaceVariant = Theme.of(context).colorScheme.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.date_range_rounded, size: 16, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                widget.title,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                    ),
              ),
            ),
            if (widget.windows.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${widget.windows.length}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.windows.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: (isDark ? Colors.white : accent).withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (isDark ? Colors.white : accent).withValues(alpha: 0.12),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.event_available_rounded,
                  size: 16,
                  color: onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.strings.isPt
                        ? 'Sem janelas específicas (usa regra geral de expediente)'
                        : 'No specific windows (uses general work-boundary rule)',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: onSurfaceVariant,
                        ),
                  ),
                ),
              ],
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (int i = 0; i < widget.windows.length; i++)
                _WindowPill(
                  window: widget.windows[i],
                  label:
                      '${widget.strings.weekdayName(widget.windows[i].dayOfWeek, short: true)} '
                      '${widget.windows[i].startHour.toString().padLeft(2, '0')}:'
                      '${widget.windows[i].startMinute.toString().padLeft(2, '0')}–'
                      '${widget.windows[i].endHour.toString().padLeft(2, '0')}:'
                      '${widget.windows[i].endMinute.toString().padLeft(2, '0')}',
                  accentColor: accent,
                  onRemove: () {
                    HapticFeedback.lightImpact();
                    final next = List<DayTimeWindow>.from(widget.windows)
                      ..removeAt(i);
                    widget.onChanged(next);
                  },
                ),
            ],
          ),
        const SizedBox(height: 10),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _isAdding
              ? _buildInlineComposer(context, isDark, accent, onSurfaceVariant)
              : OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: accent,
                    side: BorderSide(color: accent.withValues(alpha: 0.45)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.add_alarm_rounded, size: 17),
                  label: Text(
                    widget.strings.isPt
                        ? 'Adicionar Janela de Horário'
                        : 'Add Time Window',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _isAdding = true);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildInlineComposer(
    BuildContext context,
    bool isDark,
    Color accent,
    Color onSurfaceVariant,
  ) {
    final isPt = widget.strings.isPt;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (isDark
                ? SyncroColors.darkSurfaceElevated
                : SyncroColors.lightSurfaceElevated)
            .withValues(alpha: isDark ? 0.72 : 0.9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                isPt ? 'Dias da Semana' : 'Weekdays',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: onSurfaceVariant,
                ),
              ),
              const Spacer(),
              _QuickGroupChip(
                label: isPt ? 'Seg–Sex' : 'Mon–Fri',
                selected: _matchesDaySet(_weekdays),
                accent: accent,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedDays
                      ..clear()
                      ..addAll(_weekdays);
                  });
                },
              ),
              const SizedBox(width: 6),
              _QuickGroupChip(
                label: isPt ? 'Sáb–Dom' : 'Weekend',
                selected: _matchesDaySet(_weekend),
                accent: accent,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedDays
                      ..clear()
                      ..addAll(_weekend);
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final day in _orderedDays)
                _DayToggleChip(
                  label: widget.strings.weekdayName(day, short: true),
                  selected: _selectedDays.contains(day),
                  accent: accent,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      if (_selectedDays.contains(day)) {
                        if (_selectedDays.length > 1) {
                          _selectedDays.remove(day);
                        }
                      } else {
                        _selectedDays.add(day);
                      }
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isPt ? 'Atalhos de Turno' : 'Shift Presets',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _QuickGroupChip(
                label: isPt ? 'Manhã (08–12h)' : 'Morning (08–12)',
                selected: _startMinutes == 8 * 60 && _endMinutes == 12 * 60,
                accent: accent,
                onTap: () => _applyShiftPreset(8, 12),
              ),
              _QuickGroupChip(
                label: isPt ? 'Tarde (13–17h)' : 'Afternoon (13–17)',
                selected: _startMinutes == 13 * 60 && _endMinutes == 17 * 60,
                accent: accent,
                onTap: () => _applyShiftPreset(13, 17),
              ),
              _QuickGroupChip(
                label: isPt ? 'Noite (18–21h)' : 'Evening (18–21)',
                selected: _startMinutes == 18 * 60 && _endMinutes == 21 * 60,
                accent: accent,
                onTap: () => _applyShiftPreset(18, 21),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickStartTime,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(Icons.login_rounded, size: 15, color: accent),
                  label: Text(
                    '${isPt ? "Início" : "Start"}: ${_formatTime(_startTime)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickEndTime,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(Icons.logout_rounded, size: 15, color: accent),
                  label: Text(
                    '${isPt ? "Fim" : "End"}: ${_formatTime(_endTime)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _isAdding = false),
                child: Text(widget.strings.cancelAction),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed:
                    _selectedDays.isEmpty ? null : _commitSelectedWindows,
                icon: const Icon(Icons.check_rounded, size: 16),
                label: Text(
                  isPt ? 'Confirmar Janela' : 'Add Window',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WindowPill extends StatelessWidget {
  final DayTimeWindow window;
  final String label;
  final Color accentColor;
  final VoidCallback onRemove;

  const _WindowPill({
    required this.window,
    required this.label,
    required this.accentColor,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: accentColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule_rounded, size: 13, color: accentColor),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onRemove,
            borderRadius: BorderRadius.circular(10),
            child: const Padding(
              padding: EdgeInsets.all(2),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: SyncroColors.coralAlert,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickGroupChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _QuickGroupChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: 0.22)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? accent.withValues(alpha: 0.6)
                : Theme.of(context).colorScheme.outline.withValues(alpha: 0.35),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: selected
                ? accent
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _DayToggleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _DayToggleChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? accent : accent.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent : accent.withValues(alpha: 0.22),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: selected
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
