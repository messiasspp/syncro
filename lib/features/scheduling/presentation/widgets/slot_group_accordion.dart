import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../domain/models/time_range.dart';

/// Time-of-day turn bucket for grouping candidate slots.
enum SlotTurn { morning, afternoon, night }

/// Maps a [TimeRange] start hour to [SlotTurn].
SlotTurn turnForSlot(TimeRange slot) {
  final h = slot.start.hour;
  if (h < 12) return SlotTurn.morning;
  if (h < 18) return SlotTurn.afternoon;
  return SlotTurn.night;
}

/// Returns the localized label for [turn].
String turnLabel(SlotTurn turn, AppStrings strings) {
  return switch (turn) {
    SlotTurn.morning => strings.isPt ? 'Manhã' : 'Morning',
    SlotTurn.afternoon => strings.isPt ? 'Tarde' : 'Afternoon',
    SlotTurn.night => strings.isPt ? 'Noite' : 'Night',
  };
}

/// Returns the display icon for [turn].
IconData turnIcon(SlotTurn turn) {
  return switch (turn) {
    SlotTurn.morning => Icons.wb_sunny_outlined,
    SlotTurn.afternoon => Icons.light_mode_rounded,
    SlotTurn.night => Icons.nights_stay_outlined,
  };
}

/// Returns the accent color for [turn].
Color turnColor(SlotTurn turn) {
  return switch (turn) {
    SlotTurn.morning => const Color(0xFFF59E0B),
    SlotTurn.afternoon => const Color(0xFF0EA5E9),
    SlotTurn.night => const Color(0xFF8B5CF6),
  };
}

/// Stable `YYYY-MM-DD` key for grouping slots by calendar day.
String dayKeyForDate(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

/// Stable `dayKey|turn` expansion key for a day's turn section.
String turnKeyFor(String dayKey, SlotTurn turn) => '$dayKey|${turn.name}';

/// Grouped candidate slots for a single calendar day, subdivided by [SlotTurn].
class DaySlotGroup {
  final DateTime day;
  final String dayKey;
  final Map<SlotTurn, List<TimeRange>> turns;
  final int totalSlots;

  const DaySlotGroup({
    required this.day,
    required this.dayKey,
    required this.turns,
    required this.totalSlots,
  });
}

/// Groups [slots] chronologically by calendar day and then by [SlotTurn].
List<DaySlotGroup> groupSlotsByDayAndTurn(List<TimeRange> slots) {
  final dayDates = <String, DateTime>{};
  final buckets = <String, Map<SlotTurn, List<TimeRange>>>{};
  for (final slot in slots) {
    final d = DateTime(slot.start.year, slot.start.month, slot.start.day);
    final dk = dayKeyForDate(d);
    dayDates[dk] = d;
    final turn = turnForSlot(slot);
    buckets
        .putIfAbsent(dk, () => <SlotTurn, List<TimeRange>>{})
        .putIfAbsent(turn, () => <TimeRange>[])
        .add(slot);
  }

  final sortedKeys = buckets.keys.toList()
    ..sort((a, b) => dayDates[a]!.compareTo(dayDates[b]!));

  return [
    for (final dk in sortedKeys)
      () {
        final rawTurns = buckets[dk]!;
        final orderedTurns = <SlotTurn, List<TimeRange>>{};
        var total = 0;
        for (final turn in SlotTurn.values) {
          final list = rawTurns[turn];
          if (list != null && list.isNotEmpty) {
            list.sort((a, b) => a.start.compareTo(b.start));
            orderedTurns[turn] = list;
            total += list.length;
          }
        }
        return DaySlotGroup(
          day: dayDates[dk]!,
          dayKey: dk,
          turns: orderedTurns,
          totalSlots: total,
        );
      }(),
  ];
}

/// Expandable day card containing Morning/Afternoon/Night turn accordions.
class DaySlotGroupCard extends StatelessWidget {
  final DaySlotGroup group;
  final bool isToday;
  final bool isExpanded;
  final Set<String> expandedTurnKeys;
  final AppStrings strings;
  final String? actionLabel;
  final VoidCallback onToggleDay;
  final ValueChanged<SlotTurn> onToggleTurn;
  final ValueChanged<TimeRange>? onBook;

  const DaySlotGroupCard({
    super.key,
    required this.group,
    required this.isToday,
    required this.isExpanded,
    required this.expandedTurnKeys,
    required this.strings,
    this.actionLabel,
    required this.onToggleDay,
    required this.onToggleTurn,
    required this.onBook,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final turnSummary = group.turns.entries
        .map((e) => '${turnLabel(e.key, strings)} ${e.value.length}')
        .join(' • ');

    return GlassContainer(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      borderRadius: 18,
      borderColor: isExpanded ? primary.withValues(alpha: 0.45) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onToggleDay,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.calendar_today_rounded,
                      size: 16,
                      color: primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                strings.formatDateHeader(group.day),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            if (isToday) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: SyncroColors.clinicalEmerald
                                      .withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  strings.isPt ? 'HOJE' : 'TODAY',
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    color: SyncroColors.clinicalEmerald,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          turnSummary,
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
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: SyncroColors.clinicalEmerald.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${group.totalSlots}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w900,
                        color: SyncroColors.clinicalEmerald,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    isExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 22,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded) ...[
            const SizedBox(height: 10),
            for (final entry in group.turns.entries)
              TurnSlotGroupTile(
                turn: entry.key,
                slots: entry.value,
                isExpanded: expandedTurnKeys
                    .contains(turnKeyFor(group.dayKey, entry.key)),
                strings: strings,
                actionLabel: actionLabel,
                onToggle: () => onToggleTurn(entry.key),
                onBook: onBook,
              ),
          ],
        ],
      ),
    );
  }
}

/// Expandable turn section (Morning, Afternoon, Night) listing individual slots.
class TurnSlotGroupTile extends StatelessWidget {
  final SlotTurn turn;
  final List<TimeRange> slots;
  final bool isExpanded;
  final AppStrings strings;
  final String? actionLabel;
  final VoidCallback onToggle;
  final ValueChanged<TimeRange>? onBook;

  const TurnSlotGroupTile({
    super.key,
    required this.turn,
    required this.slots,
    required this.isExpanded,
    required this.strings,
    this.actionLabel,
    required this.onToggle,
    required this.onBook,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = turnColor(turn);
    final spanText = slots.length == 1
        ? strings.formatTimeRange(slots.first)
        : '${strings.formatTime(slots.first.start)} – ${strings.formatTime(slots.last.start)}';

    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: (isDark ? Colors.white : Colors.black)
            .withValues(alpha: isDark ? 0.04 : 0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isExpanded
              ? accent.withValues(alpha: 0.45)
              : accent.withValues(alpha: 0.18),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      turnIcon(turn),
                      size: 16,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          turnLabel(turn, strings),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                        Text(
                          spanText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2.5,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      strings.isPt
                          ? '${slots.length} ${slots.length == 1 ? 'vaga' : 'vagas'}'
                          : '${slots.length} ${slots.length == 1 ? 'slot' : 'slots'}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    isExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 20,
                    color: accent,
                  ),
                ],
              ),
            ),
          ),
          if (isExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              child: Column(
                children: [
                  for (final slot in slots)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.black : Colors.white)
                            .withValues(alpha: isDark ? 0.25 : 0.72),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.08),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 15,
                            color: accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${strings.formatTimeRange(slot)} (${slot.duration.inMinutes}m)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            onPressed:
                                onBook == null ? null : () => onBook!(slot),
                            child: Text(
                              actionLabel ?? strings.bookSlotButton,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Modal bottom sheet allowing the user to pick a collision-free [TimeRange]
/// grouped by Day -> Turn (Morning / Afternoon / Night) -> Slots.
class FreeSlotPickerSheet extends StatefulWidget {
  final List<TimeRange> slots;
  final AppStrings strings;
  final String? subtitle;

  const FreeSlotPickerSheet({
    super.key,
    required this.slots,
    required this.strings,
    this.subtitle,
  });

  static Future<TimeRange?> show(
    BuildContext context, {
    required List<TimeRange> slots,
    required AppStrings strings,
    String? subtitle,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet<TimeRange>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => FreeSlotPickerSheet(
        slots: slots,
        strings: strings,
        subtitle: subtitle,
      ),
    );
  }

  @override
  State<FreeSlotPickerSheet> createState() => _FreeSlotPickerSheetState();
}

class _FreeSlotPickerSheetState extends State<FreeSlotPickerSheet> {
  final Set<String> _expandedDayKeys = <String>{};
  final Set<String> _expandedTurnKeys = <String>{};
  late final List<DaySlotGroup> _dayGroups;

  @override
  void initState() {
    super.initState();
    _dayGroups = groupSlotsByDayAndTurn(widget.slots);
    if (widget.slots.length <= 4) {
      for (final slot in widget.slots) {
        final dk = dayKeyForDate(slot.start);
        _expandedDayKeys.add(dk);
        _expandedTurnKeys.add(turnKeyFor(dk, turnForSlot(slot)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final pickLabel = widget.strings.isPt ? 'Escolher' : 'Pick';

    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      maxChildSize: 0.92,
      minChildSize: 0.45,
      expand: false,
      builder: (context, scrollController) {
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              decoration: BoxDecoration(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                color: isDark
                    ? SyncroColors.darkSurface.withValues(alpha: 0.94)
                    : Colors.white.withValues(alpha: 0.96),
                border: Border(
                  top: BorderSide(
                    color: primary.withValues(alpha: 0.40),
                    width: 1.4,
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  Center(
                    child: Container(
                      width: 44,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            color: primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.strings.isPt
                                    ? 'Escolher Horário Livre'
                                    : 'Find Next Free Slot',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              if (widget.subtitle != null &&
                                  widget.subtitle!.trim().isNotEmpty)
                                Text(
                                  widget.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                      ),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 22),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  if (_dayGroups.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                      child: Text(
                        widget.strings.isPt
                            ? '${widget.slots.length} horários livres em ${_dayGroups.length} dias • Toque no dia e turno'
                            : '${widget.slots.length} available slots across ${_dayGroups.length} days • Tap day & turn',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                    ),
                  Expanded(
                    child: _dayGroups.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.event_busy_rounded,
                                    size: 40,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    widget.strings.isPt
                                        ? 'Nenhum horário livre encontrado nos próximos 14 dias.'
                                        : 'No collision-free slots found in the next 14 days.',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: scrollController,
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                            itemCount: _dayGroups.length,
                            itemBuilder: (context, index) {
                              final group = _dayGroups[index];
                              return DaySlotGroupCard(
                                group: group,
                                isToday: group.day == today,
                                isExpanded:
                                    _expandedDayKeys.contains(group.dayKey),
                                expandedTurnKeys: _expandedTurnKeys,
                                strings: widget.strings,
                                actionLabel: pickLabel,
                                onToggleDay: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    if (!_expandedDayKeys.remove(group.dayKey)) {
                                      _expandedDayKeys.add(group.dayKey);
                                    }
                                  });
                                },
                                onToggleTurn: (turn) {
                                  HapticFeedback.selectionClick();
                                  final tk = turnKeyFor(group.dayKey, turn);
                                  setState(() {
                                    if (!_expandedTurnKeys.remove(tk)) {
                                      _expandedTurnKeys.add(tk);
                                    }
                                  });
                                },
                                onBook: (slot) {
                                  HapticFeedback.mediumImpact();
                                  Navigator.of(context).pop(slot);
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
