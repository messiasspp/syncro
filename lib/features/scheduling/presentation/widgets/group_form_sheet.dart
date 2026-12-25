import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../domain/models/event_type.dart';
import '../providers/scheduling_providers.dart';
import 'confirmation_sheet.dart';
import 'day_time_window_editor.dart';

/// Forces uppercase ASCII alphanumeric Group codes (max 4 chars).
class UpperCaseCodeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final sanitized = EventType.sanitizeCode(newValue.text);
    return TextEditingValue(
      text: sanitized,
      selection: TextSelection.collapsed(offset: sanitized.length),
    );
  }
}

/// Frosted glassmorphic bottom sheet for creating or editing a Group ([EventType]).
class GroupFormSheet extends ConsumerStatefulWidget {
  final EventType? existing;

  const GroupFormSheet({super.key, this.existing});

  static Future<EventType?> show(
    BuildContext context, {
    EventType? existing,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet<EventType>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => GroupFormSheet(existing: existing),
    );
  }

  @override
  ConsumerState<GroupFormSheet> createState() => _GroupFormSheetState();
}

class _GroupFormSheetState extends ConsumerState<GroupFormSheet> {
  static const List<String> _paletteHexes = [
    '#6366F1',
    '#14B8A6',
    '#8B5CF6',
    '#EC4899',
    '#F59E0B',
    '#3B82F6',
    '#10B981',
    '#F43F5E',
  ];

  static const List<int> _durationPresets = [30, 45, 60, 90, 120];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _codeCtrl;
  late WorkHoursConstraint _selectedConstraint;
  late SchedulingMode _selectedMode;
  late String _selectedHex;
  late int _minMinutes;
  late int _maxMinutes;
  late int _preBufferMinutes;
  late int _postBufferMinutes;
  late bool _userEditedCode;
  late List<DayTimeWindow> _customWindows;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _codeCtrl = TextEditingController(text: existing?.effectiveCode ?? '');
    _selectedConstraint =
        existing?.workHoursConstraint ?? WorkHoursConstraint.outsideWorkHours;
    _selectedMode = existing?.schedulingMode ?? SchedulingMode.suggestTopRanked;
    _selectedHex = existing?.colorHex ?? '#6366F1';
    _minMinutes = (existing?.minDuration.inMinutes ?? 45).clamp(15, 240);
    _maxMinutes = (existing?.maxDuration.inMinutes ?? 60).clamp(_minMinutes, 240);
    _preBufferMinutes = (existing?.bufferBefore.inMinutes ?? 10).clamp(0, 60);
    _postBufferMinutes = (existing?.bufferAfter.inMinutes ?? 10).clamp(0, 60);
    _userEditedCode = existing != null && existing.code.trim().isNotEmpty;
    _customWindows =
        List<DayTimeWindow>.from(existing?.allowedTimeWindows ?? const []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  List<String> get _colorOptions {
    final existingHex = widget.existing?.colorHex;
    return [
      ..._paletteHexes,
      if (existingHex != null && !_paletteHexes.contains(existingHex))
        existingHex,
    ];
  }

  String get _previewCode {
    final cleaned = EventType.sanitizeCode(_codeCtrl.text);
    if (cleaned.isNotEmpty) return cleaned;
    final name = _nameCtrl.text.trim();
    if (name.isNotEmpty) return EventType.generateDefaultCode(name);
    return 'GRP';
  }

  Future<void> _save(AppStrings strings) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _isSaving) return;

    setState(() => _isSaving = true);
    final finalCode = EventType.sanitizeCode(
      _codeCtrl.text.trim().isNotEmpty
          ? _codeCtrl.text.trim()
          : EventType.generateDefaultCode(name),
    );

    final existing = widget.existing;
    final primaryCal = ref.read(activePrimaryCalendarProvider);
    final initialCalId = (primaryCal != null &&
            primaryCal.name.trim().toLowerCase() == 'syncro')
        ? primaryCal.id
        : null;

    final newEt = EventType(
      id: existing?.id ?? 'et_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      code: finalCode,
      colorHex: _selectedHex,
      workHoursConstraint: _selectedConstraint,
      minDuration: Duration(minutes: _minMinutes),
      maxDuration: Duration(
        minutes: _maxMinutes < _minMinutes ? _minMinutes : _maxMinutes,
      ),
      bufferBefore: Duration(minutes: _preBufferMinutes),
      bufferAfter: Duration(minutes: _postBufferMinutes),
      schedulingMode: _selectedMode,
      allowedTimeWindows: _customWindows,
      calendarMappingId: existing?.calendarMappingId ?? initialCalId,
    );

    final repo = ref.read(schedulingRepositoryProvider);
    await repo.upsertEventType(newEt);
    try {
      await ref
          .read(calendarSyncServiceProvider)
          .ensureDedicatedCalendarForEventType(newEt);
      if (existing != null) {
        await runTrackedCalendarSync(ref);
      }
      ref.invalidate(externalCalendarsFutureProvider);
      ref.invalidate(externalCalendarEventsProvider);
    } catch (_) {}

    final saved = await repo.getEventTypeById(newEt.id) ?? newEt;
    if (mounted) Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = parseHexColor(_selectedHex);
    final onSurfaceVariant = Theme.of(context).colorScheme.onSurfaceVariant;
    final isPt = strings.isPt;
    final durBadge = _minMinutes == _maxMinutes
        ? '${_minMinutes}m'
        : '$_minMinutes–${_maxMinutes}m';

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.90,
              ),
              decoration: BoxDecoration(
                color: (isDark ? const Color(0xFF141824) : Colors.white)
                    .withValues(alpha: 0.94),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: isDark ? 0.14 : 0.7),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 10),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.28),
                                blurRadius: 12,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.workspaces_rounded,
                            color: accent,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.existing != null
                                    ? (isPt ? 'Editar Grupo' : 'Edit Group')
                                    : (isPt ? 'Novo Grupo' : 'New Group'),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                isPt
                                    ? 'Configure código, cores e regras inteligentes'
                                    : 'Configure code, color & smart scheduling rules',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Live Calendar Preview Banner
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  accent.withValues(alpha: isDark ? 0.22 : 0.14),
                                  accent.withValues(alpha: isDark ? 0.08 : 0.05),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: accent.withValues(alpha: 0.42),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: accent,
                                    boxShadow: [
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.7),
                                        blurRadius: 8,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(7),
                                  ),
                                  child: Text(
                                    _previewCode,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '$_previewCode - ${isPt ? "Paciente 101" : "Patient 101"}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  durBadge,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Section 1: Identity & Color Palette
                          _SectionHeader(
                            title: isPt
                                ? 'Identidade e Cor'
                                : 'Identity & Color',
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: _nameCtrl,
                                  textCapitalization: TextCapitalization.words,
                                  onChanged: (val) {
                                    setState(() {
                                      if (!_userEditedCode) {
                                        _codeCtrl.text = val.trim().isEmpty
                                            ? ''
                                            : EventType.generateDefaultCode(val);
                                      }
                                    });
                                  },
                                  decoration: InputDecoration(
                                    prefixIcon: const Icon(
                                      Icons.label_outline_rounded,
                                      size: 19,
                                    ),
                                    labelText:
                                        isPt ? 'Nome do Grupo' : 'Group Name',
                                    hintText: isPt
                                        ? 'Ex: Consultas, Terapia, Amigos'
                                        : 'e.g. Consultations, Therapy, Friends',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: _codeCtrl,
                                  textCapitalization:
                                      TextCapitalization.characters,
                                  inputFormatters: [UpperCaseCodeFormatter()],
                                  onChanged: (_) {
                                    setState(() => _userEditedCode = true);
                                  },
                                  decoration: InputDecoration(
                                    labelText:
                                        isPt ? 'Código (4)' : 'Code (Max 4)',
                                    hintText: 'CON',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final hex in _colorOptions)
                                _ColorSwatchButton(
                                  color: parseHexColor(hex),
                                  selected: _selectedHex == hex,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _selectedHex = hex);
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Section 2: Smart Rules
                          _SectionHeader(
                            title: isPt ? 'Regras Inteligentes' : 'Smart Rules',
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _RuleTile(
                                  icon: Icons.work_outline_rounded,
                                  label: strings.workHoursOnlyLabel,
                                  selected: _selectedConstraint ==
                                      WorkHoursConstraint.workHoursOnly,
                                  accent: accent,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedConstraint =
                                          WorkHoursConstraint.workHoursOnly,
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _RuleTile(
                                  icon: Icons.nights_stay_outlined,
                                  label: strings.outsideWorkHoursLabel,
                                  selected: _selectedConstraint ==
                                      WorkHoursConstraint.outsideWorkHours,
                                  accent: accent,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedConstraint =
                                          WorkHoursConstraint.outsideWorkHours,
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _RuleTile(
                                  icon: Icons.all_inclusive_rounded,
                                  label: strings.bothFlexibleLabel,
                                  selected: _selectedConstraint ==
                                      WorkHoursConstraint.bothFlexible,
                                  accent: accent,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedConstraint =
                                          WorkHoursConstraint.bothFlexible,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _RuleTile(
                                  icon: Icons.auto_awesome_rounded,
                                  label: strings.suggestTopRankedLabel,
                                  selected: _selectedMode ==
                                      SchedulingMode.suggestTopRanked,
                                  accent: accent,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedMode =
                                          SchedulingMode.suggestTopRanked,
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _RuleTile(
                                  icon: Icons.bolt_rounded,
                                  label: strings.instantAutoLabel,
                                  selected: _selectedMode ==
                                      SchedulingMode.instantAuto,
                                  accent: accent,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedMode =
                                          SchedulingMode.instantAuto,
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Section 3: Duration & Buffers
                          _SectionHeader(
                            title: isPt
                                ? 'Duração e Margens (Buffers)'
                                : 'Duration & Buffers',
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final mins in _durationPresets)
                                ChoiceChip(
                                  label: Text(
                                    '${mins}m',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  selected: _minMinutes == mins &&
                                      _maxMinutes == mins,
                                  onSelected: (_) {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _minMinutes = mins;
                                      _maxMinutes = mins;
                                    });
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _MinuteStepperCard(
                                  label: isPt ? 'Duração Mín' : 'Min Duration',
                                  minutes: _minMinutes,
                                  accent: accent,
                                  canDecrement: _minMinutes > 15,
                                  canIncrement: _minMinutes < 240,
                                  onDecrement: () {
                                    setState(() {
                                      _minMinutes =
                                          (_minMinutes - 5).clamp(15, 240);
                                    });
                                  },
                                  onIncrement: () {
                                    setState(() {
                                      _minMinutes =
                                          (_minMinutes + 5).clamp(15, 240);
                                      if (_maxMinutes < _minMinutes) {
                                        _maxMinutes = _minMinutes;
                                      }
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _MinuteStepperCard(
                                  label: isPt ? 'Duração Máx' : 'Max Duration',
                                  minutes: _maxMinutes,
                                  accent: accent,
                                  canDecrement: _maxMinutes > _minMinutes,
                                  canIncrement: _maxMinutes < 240,
                                  onDecrement: () {
                                    setState(() {
                                      _maxMinutes = (_maxMinutes - 5)
                                          .clamp(_minMinutes, 240);
                                    });
                                  },
                                  onIncrement: () {
                                    setState(() {
                                      _maxMinutes = (_maxMinutes + 5)
                                          .clamp(_minMinutes, 240);
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _MinuteStepperCard(
                                  label: isPt ? 'Pré-Buffer' : 'Pre-Buffer',
                                  minutes: _preBufferMinutes,
                                  accent: accent,
                                  canDecrement: _preBufferMinutes > 0,
                                  canIncrement: _preBufferMinutes < 60,
                                  onDecrement: () {
                                    setState(() {
                                      _preBufferMinutes =
                                          (_preBufferMinutes - 5).clamp(0, 60);
                                    });
                                  },
                                  onIncrement: () {
                                    setState(() {
                                      _preBufferMinutes =
                                          (_preBufferMinutes + 5).clamp(0, 60);
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _MinuteStepperCard(
                                  label: isPt ? 'Pós-Buffer' : 'Post-Buffer',
                                  minutes: _postBufferMinutes,
                                  accent: accent,
                                  canDecrement: _postBufferMinutes > 0,
                                  canIncrement: _postBufferMinutes < 60,
                                  onDecrement: () {
                                    setState(() {
                                      _postBufferMinutes =
                                          (_postBufferMinutes - 5).clamp(0, 60);
                                    });
                                  },
                                  onIncrement: () {
                                    setState(() {
                                      _postBufferMinutes =
                                          (_postBufferMinutes + 5).clamp(0, 60);
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Section 4: Allowed Time Windows
                          DayTimeWindowEditor(
                            windows: _customWindows,
                            onChanged: (next) =>
                                setState(() => _customWindows = next),
                            strings: strings,
                            title: strings.allowedWindowsLabel,
                            accentColor: accent,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: Colors.white
                              .withValues(alpha: isDark ? 0.08 : 0.4),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(strings.cancelAction),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: _nameCtrl.text.trim().isEmpty || _isSaving
                                ? null
                                : () => _save(strings),
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.check_circle_outline_rounded),
                            label: Text(
                              isPt ? 'Salvar Grupo' : 'Save Group',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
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

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }
}

class _ColorSwatchButton extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorSwatchButton({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: selected ? Colors.white : Colors.transparent,
            width: 2.5,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: color.withValues(alpha: 0.65),
                blurRadius: 12,
                spreadRadius: 1,
              ),
          ],
        ),
        child: selected
            ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
            : null,
      ),
    );
  }
}

class _RuleTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _RuleTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.24 : 0.14)
              : (isDark
                  ? SyncroColors.darkSurfaceElevated.withValues(alpha: 0.55)
                  : SyncroColors.lightSurfaceElevated.withValues(alpha: 0.7)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? accent
                : Theme.of(context).colorScheme.outline.withValues(alpha: 0.22),
            width: selected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? accent
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 5),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: selected
                    ? accent
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MinuteStepperCard extends StatelessWidget {
  final String label;
  final int minutes;
  final Color accent;
  final bool canDecrement;
  final bool canIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;

  const _MinuteStepperCard({
    required this.label,
    required this.minutes,
    required this.accent,
    required this.canDecrement,
    required this.canIncrement,
    required this.onDecrement,
    required this.onIncrement,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: (isDark
                ? SyncroColors.darkSurfaceElevated
                : SyncroColors.lightSurfaceElevated)
            .withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StepIconButton(
                icon: Icons.remove_rounded,
                enabled: canDecrement,
                accent: accent,
                onTap: onDecrement,
              ),
              Text(
                '${minutes}m',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
              _StepIconButton(
                icon: Icons.add_rounded,
                enabled: canIncrement,
                accent: accent,
                onTap: onIncrement,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepIconButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final Color accent;
  final VoidCallback onTap;

  const _StepIconButton({
    required this.icon,
    required this.enabled,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled
          ? () {
              HapticFeedback.selectionClick();
              onTap();
            }
          : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled
              ? accent.withValues(alpha: 0.16)
              : Colors.grey.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 16,
          color: enabled ? accent : Colors.grey.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
