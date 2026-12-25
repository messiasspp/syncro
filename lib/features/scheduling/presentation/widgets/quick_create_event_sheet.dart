import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/services/local_notification_service.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../domain/models/appointment.dart';
import '../../domain/models/entity.dart';
import '../../domain/models/event_type.dart';
import '../../domain/models/time_range.dart';
import '../providers/scheduling_providers.dart';
import 'confirmation_sheet.dart';
import 'group_form_sheet.dart';
import 'person_form_sheet.dart';

/// Fast manual Quick-Create Event bottom sheet triggered from Agenda `+` FAB.
/// Lets the user choose a Group, Primary + Additional People, Date, Start Time,
/// and Duration, checks live calendar conflicts, and saves + syncs immediately.
class QuickCreateEventSheet extends ConsumerStatefulWidget {
  final VoidCallback onOpenSmartScheduler;

  const QuickCreateEventSheet({
    super.key,
    required this.onOpenSmartScheduler,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onOpenSmartScheduler,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => QuickCreateEventSheet(
        onOpenSmartScheduler: onOpenSmartScheduler,
      ),
    );
  }

  @override
  ConsumerState<QuickCreateEventSheet> createState() =>
      _QuickCreateEventSheetState();
}

class _QuickCreateEventSheetState
    extends ConsumerState<QuickCreateEventSheet> {
  static const List<int> _presetDurations = [30, 45, 60, 90, 120];

  String? _selectedEventTypeId;
  String? _primaryEntityId;
  final Set<String> _additionalEntityIds = <String>{};
  final List<Entity> _createdEntities = [];
  final List<EventType> _createdEventTypes = [];
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  int _durationMinutes = 60;
  final TextEditingController _locationCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();

  bool _isCheckingConflicts = false;
  bool _isSaving = false;
  List<TimeRange> _conflictingBusySlots = const [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final nextHour = now.minute >= 30 ? now.hour + 2 : now.hour + 1;
    final initial = DateTime(now.year, now.month, now.day).add(
      Duration(hours: nextHour),
    );
    _selectedDate = DateTime(initial.year, initial.month, initial.day);
    _selectedTime = TimeOfDay(hour: initial.hour, minute: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkConflicts());
  }

  @override
  void dispose() {
    _locationCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _createPersonInline(List<EventType> eventTypes) async {
    final created = await PersonFormSheet.show(
      context,
      initialEventTypes: eventTypes,
    );
    if (created != null && mounted) {
      setState(() {
        _createdEntities.removeWhere((e) => e.id == created.id);
        _createdEntities.add(created);
        _primaryEntityId = created.id;
        _additionalEntityIds.remove(created.id);
        _selectedEventTypeId ??= created.defaultEventTypeId;
      });
    }
  }

  Future<void> _createGroupInline() async {
    final created = await GroupFormSheet.show(context);
    if (created != null && mounted) {
      setState(() {
        _createdEventTypes.removeWhere((et) => et.id == created.id);
        _createdEventTypes.add(created);
        _selectedEventTypeId = created.id;
        final dur = created.minDuration.inMinutes;
        if (_presetDurations.contains(dur)) {
          _durationMinutes = dur;
        }
      });
      _checkConflicts();
    }
  }

  TimeRange get _proposedRange {
    final start = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );
    return TimeRange(
      start: start,
      end: start.add(Duration(minutes: _durationMinutes)),
    );
  }

  void _initDefaultsIfNeeded(
    List<EventType> eventTypes,
    List<Entity> entities,
  ) {
    if (_selectedEventTypeId == null && eventTypes.isNotEmpty) {
      final firstGroup = eventTypes.first;
      _selectedEventTypeId = firstGroup.id;
      final defaultDur = firstGroup.minDuration.inMinutes;
      if (_presetDurations.contains(defaultDur)) {
        _durationMinutes = defaultDur;
      }
    }
    if (_primaryEntityId == null && entities.isNotEmpty) {
      final matching = entities.where(
        (e) => e.defaultEventTypeId == _selectedEventTypeId,
      );
      _primaryEntityId =
          (matching.isNotEmpty ? matching.first : entities.first).id;
    }
  }

  Future<void> _checkConflicts() async {
    if (!mounted) return;
    setState(() => _isCheckingConflicts = true);
    try {
      final syncService = ref.read(calendarSyncServiceProvider);
      final dayStart = DateTime(
        _selectedDate.year,
        _selectedDate.month,
        _selectedDate.day,
      );
      final dayEnd = dayStart.add(const Duration(days: 1));
      final busySlots = await syncService.fetchMergedBusySlots(
        TimeRange(start: dayStart, end: dayEnd),
      );
      final proposed = _proposedRange;
      final hits = busySlots.where((slot) => slot.overlaps(proposed)).toList();
      if (mounted) {
        setState(() {
          _conflictingBusySlots = hits;
          _isCheckingConflicts = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _conflictingBusySlots = const [];
          _isCheckingConflicts = false;
        });
      }
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (picked == null || !mounted) return;
    setState(() => _selectedDate = picked);
    await _checkConflicts();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked == null || !mounted) return;
    setState(() => _selectedTime = picked);
    await _checkConflicts();
  }

  Future<void> _saveAndSync(
    AppStrings strings,
    List<EventType> eventTypes,
    List<Entity> entities,
  ) async {
    final eventTypeId = _selectedEventTypeId;
    final primaryId = _primaryEntityId;
    if (eventTypeId == null || primaryId == null) return;

    setState(() => _isSaving = true);
    final selectedEntityIds = <String>{
      primaryId,
      ..._additionalEntityIds,
    }.toList();

    final repo = ref.read(schedulingRepositoryProvider);
    final syncService = ref.read(calendarSyncServiceProvider);
    final leadMinutes = ref.read(reminderLeadMinutesProvider);
    final eventType = eventTypes.where((e) => e.id == eventTypeId).firstOrNull;
    final entityById = {for (final e in entities) e.id: e};
    final proposed = _proposedRange;
    final baseMicros = DateTime.now().microsecondsSinceEpoch;
    final cleanLocation = _locationCtrl.text.trim();
    final cleanNotes = _notesCtrl.text.trim();

    var syncFailed = false;
    final savedAppointments = <Appointment>[];

    for (var i = 0; i < selectedEntityIds.length; i++) {
      final entityId = selectedEntityIds[i];
      final apt = Appointment(
        id: 'apt_${baseMicros}_$i',
        entityId: entityId,
        eventTypeId: eventTypeId,
        timeRange: proposed,
        status: AppointmentStatus.confirmed,
        location: cleanLocation.isEmpty ? null : cleanLocation,
        notes: cleanNotes.isEmpty ? null : cleanNotes,
      );
      await repo.upsertAppointment(apt);
      Appointment finalApt = apt;
      try {
        finalApt = await syncService.pushAppointmentToCalendar(apt);
      } catch (_) {
        syncFailed = true;
      }
      savedAppointments.add(finalApt);
    }

    if (leadMinutes > 0 && savedAppointments.isNotEmpty) {
      await LocalNotificationService.instance.syncUpcomingReminders(
        appointments: savedAppointments,
        leadMinutes: leadMinutes,
        eventTypesById: {if (eventType != null) eventType.id: eventType},
        entitiesById: entityById,
      );
    }

    ref.invalidate(appointmentsStreamProvider);
    ref.invalidate(externalCalendarEventsProvider);
    ref.invalidate(calendarConflictsProvider);

    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          syncFailed
              ? (strings.isPt
                  ? 'Salvo localmente (permissão de calendário pendente).'
                  : 'Saved locally (calendar sync permission pending).')
              : (strings.isPt
                  ? '${savedAppointments.length} evento(s) salvo(s) e sincronizado(s)!'
                  : '${savedAppointments.length} event(s) saved & synced!'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final streamTypes =
        ref.watch(eventTypesStreamProvider).valueOrNull ?? const <EventType>[];
    final streamEntities =
        ref.watch(entitiesStreamProvider).valueOrNull ?? const <Entity>[];
    final eventTypes = {
      for (final et in streamTypes) et.id: et,
      for (final et in _createdEventTypes) et.id: et,
    }.values.toList();
    final entities = {
      for (final e in streamEntities) e.id: e,
      for (final e in _createdEntities) e.id: e,
    }.values.toList();
    _initDefaultsIfNeeded(eventTypes, entities);

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedGroup = eventTypes
        .where((e) => e.id == _selectedEventTypeId)
        .firstOrNull;
    final accentColor = selectedGroup != null
        ? parseHexColor(selectedGroup.colorHex)
        : SyncroColors.electricIndigo;

    final otherEntities =
        entities.where((e) => e.id != _primaryEntityId).toList();
    final proposed = _proposedRange;
    final dateText = strings.formatShortDate(_selectedDate);
    final startText = strings.formatTime(proposed.start);
    final endText = strings.formatTime(proposed.end);

    return SafeArea(
      top: false,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.88,
            ),
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.of(context).viewInsets.bottom,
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
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: accentColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.add_task_rounded,
                          color: accentColor,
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
                                  ? 'Novo Evento Rápido'
                                  : 'Quick-Create Event',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              strings.isPt
                                  ? 'Crie e sincronize direto com sua agenda'
                                  : 'Create and sync directly to your calendar',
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
                      TextButton.icon(
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onOpenSmartScheduler();
                        },
                        icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                        label: Text(
                          strings.isPt ? 'Motor IA' : 'Smart Slot Finder',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  if (eventTypes.isEmpty || entities.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.isPt
                                ? 'Cadastre ao menos um Grupo e uma Pessoa antes de criar um evento.'
                                : 'Create at least one Group and one Person before quick-creating an event.',
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (eventTypes.isEmpty)
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.add_rounded, size: 17),
                                  label: Text(strings.newEventTypeButton),
                                  onPressed: () => _createGroupInline(),
                                ),
                              if (entities.isEmpty)
                                FilledButton.tonalIcon(
                                  icon: const Icon(
                                    Icons.person_add_alt_1_rounded,
                                    size: 17,
                                  ),
                                  label: Text(strings.newEntityButton),
                                  onPressed: () =>
                                      _createPersonInline(eventTypes),
                                ),
                            ],
                          ),
                        ],
                      ),
                    )
                  else ...[
                    // Group Selector
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('qc_group_$_selectedEventTypeId'),
                            isExpanded: true,
                            initialValue: _selectedEventTypeId,
                            decoration: InputDecoration(
                              labelText: strings.isPt ? 'Grupo' : 'Group',
                              prefixIcon:
                                  const Icon(Icons.workspaces_rounded, size: 19),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            items: [
                              for (final et in eventTypes)
                                DropdownMenuItem(
                                  value: et.id,
                                  child: Text(
                                    '${et.effectiveCode} • ${et.name}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (val) {
                              if (val == null) return;
                              final grp = eventTypes
                                  .where((e) => e.id == val)
                                  .firstOrNull;
                              setState(() {
                                _selectedEventTypeId = val;
                                if (grp != null &&
                                    _presetDurations
                                        .contains(grp.minDuration.inMinutes)) {
                                  _durationMinutes = grp.minDuration.inMinutes;
                                }
                              });
                              _checkConflicts();
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: strings.newEventTypeButton,
                          icon: const Icon(Icons.add_rounded, size: 20),
                          onPressed: _createGroupInline,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Primary Person Selector
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('qc_person_$_primaryEntityId'),
                            isExpanded: true,
                            initialValue: _primaryEntityId,
                            decoration: InputDecoration(
                              labelText: strings.isPt
                                  ? 'Pessoa Principal'
                                  : 'Primary Person',
                              prefixIcon:
                                  const Icon(Icons.person_rounded, size: 19),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            items: [
                              for (final person in entities)
                                DropdownMenuItem(
                                  value: person.id,
                                  child: Text(
                                    person.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (val) {
                              if (val == null) return;
                              setState(() {
                                _primaryEntityId = val;
                                _additionalEntityIds.remove(val);
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          tooltip: strings.newEntityButton,
                          icon: const Icon(
                            Icons.person_add_alt_1_rounded,
                            size: 20,
                          ),
                          onPressed: () => _createPersonInline(eventTypes),
                        ),
                      ],
                    ),

                    if (otherEntities.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        strings.isPt
                            ? 'Pessoas adicionais (opcional)'
                            : 'Additional People (optional)',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final person in otherEntities)
                            FilterChip(
                              label: Text(
                                person.name,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected:
                                  _additionalEntityIds.contains(person.id),
                              onSelected: (selected) {
                                setState(() {
                                  if (selected) {
                                    _additionalEntityIds.add(person.id);
                                  } else {
                                    _additionalEntityIds.remove(person.id);
                                  }
                                });
                              },
                            ),
                          ActionChip(
                            avatar: const Icon(Icons.add_rounded, size: 15),
                            label: Text(
                              strings.newEntityButton,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _createPersonInline(eventTypes),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 12),

                    // Date & Start Time Pickers
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: OutlinedButton.icon(
                            onPressed: _pickDate,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 13,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(
                              Icons.calendar_today_rounded,
                              size: 16,
                            ),
                            label: Text(
                              dateText,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: OutlinedButton.icon(
                            onPressed: _pickTime,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 13,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(
                              Icons.schedule_rounded,
                              size: 16,
                            ),
                            label: Text(
                              '$startText–$endText',
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Duration Preset Chips
                    Text(
                      strings.isPt ? 'Duração' : 'Duration',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final mins in _presetDurations)
                          ChoiceChip(
                            label: Text(
                              '${mins}m',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            selected: _durationMinutes == mins,
                            onSelected: (selected) {
                              if (!selected) return;
                              setState(() => _durationMinutes = mins);
                              _checkConflicts();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Location (optional)
                    TextField(
                      controller: _locationCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: strings.isPt
                            ? 'Local (opcional)'
                            : 'Location (optional)',
                        hintText: strings.isPt
                            ? 'Ex: Consultório, Clínica ou Google Meet'
                            : 'e.g. Room 204, Clinic, or Meet link',
                        prefixIcon:
                            const Icon(Icons.location_on_outlined, size: 19),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Notes (optional)
                    TextField(
                      controller: _notesCtrl,
                      minLines: 1,
                      maxLines: 3,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: strings.isPt
                            ? 'Observações (opcional)'
                            : 'Notes (optional)',
                        hintText: strings.isPt
                            ? 'Preparo, lembretes ou detalhes...'
                            : 'Prep steps, reminders, or details...',
                        prefixIcon: const Icon(Icons.notes_rounded, size: 19),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Live Conflict Status Banner
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: (_isCheckingConflicts
                                ? SyncroColors.electricIndigo
                                : _conflictingBusySlots.isNotEmpty
                                    ? SyncroColors.coralAlert
                                    : SyncroColors.clinicalEmerald)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: (_isCheckingConflicts
                                  ? SyncroColors.electricIndigo
                                  : _conflictingBusySlots.isNotEmpty
                                      ? SyncroColors.coralAlert
                                      : SyncroColors.clinicalEmerald)
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (_isCheckingConflicts)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          else
                            Icon(
                              _conflictingBusySlots.isNotEmpty
                                  ? Icons.warning_amber_rounded
                                  : Icons.verified_rounded,
                              size: 18,
                              color: _conflictingBusySlots.isNotEmpty
                                  ? SyncroColors.coralAlert
                                  : SyncroColors.clinicalEmerald,
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _isCheckingConflicts
                                  ? (strings.isPt
                                      ? 'Verificando disponibilidade no calendário...'
                                      : 'Checking live calendar availability...')
                                  : _conflictingBusySlots.isNotEmpty
                                      ? (strings.isPt
                                          ? 'Conflito detectado com ${_conflictingBusySlots.length} compromisso(s) (${strings.formatTime(_conflictingBusySlots.first.start)} - ${strings.formatTime(_conflictingBusySlots.first.end)}).'
                                          : 'Conflict detected with ${_conflictingBusySlots.length} event(s) (${strings.formatTime(_conflictingBusySlots.first.start)} - ${strings.formatTime(_conflictingBusySlots.first.end)}).')
                                      : (strings.isPt
                                          ? 'Horário livre — sem conflitos nos calendários.'
                                          : 'Slot is clear — no calendar conflicts detected.'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _isCheckingConflicts
                                    ? SyncroColors.electricIndigo
                                    : _conflictingBusySlots.isNotEmpty
                                        ? SyncroColors.coralAlert
                                        : SyncroColors.clinicalEmerald,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Save & Sync CTA
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _conflictingBusySlots.isNotEmpty
                              ? SyncroColors.coralAlert
                              : accentColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: _isSaving
                            ? null
                            : () => _saveAndSync(strings, eventTypes, entities),
                        icon: _isSaving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.cloud_done_rounded),
                        label: Text(
                          _conflictingBusySlots.isNotEmpty
                              ? (strings.isPt
                                  ? 'Salvar e Sincronizar Mesmo Assim'
                                  : 'Save & Sync Anyway')
                              : (strings.isPt
                                  ? 'Salvar e Sincronizar'
                                  : 'Save & Sync'),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
