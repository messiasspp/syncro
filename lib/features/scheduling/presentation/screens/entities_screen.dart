import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../../../core/widgets/glass_container.dart';
import '../../../../core/widgets/windowed_pager.dart';
import '../../domain/models/appointment.dart';
import '../../domain/models/entity.dart';
import '../../domain/models/event_type.dart';
import '../../domain/models/protocol_enrollment.dart';
import '../../domain/models/work_schedule.dart';
import '../../domain/services/protocol_cascade_service.dart';
import '../providers/scheduling_providers.dart';
import '../widgets/confirmation_sheet.dart';
import '../widgets/person_form_sheet.dart';

/// Tab 3: Glassmorphic Directory of Participants (Friends & Clinical Patients)
/// with 24-Visit Protocol Heatmap & Roadmaps.
class EntitiesScreen extends ConsumerStatefulWidget {
  const EntitiesScreen({super.key});

  @override
  ConsumerState<EntitiesScreen> createState() => _EntitiesScreenState();

  static Future<void> showCreateEntityDialog(
    BuildContext context,
    WidgetRef ref,
    AppStrings strings,
    List<EventType> eventTypes,
  ) =>
      _showCreateEntityDialog(context, ref, strings, eventTypes);
}

class _EntitiesScreenState extends ConsumerState<EntitiesScreen> {
  /// 10 participant cards per page, at most 30 mounted at once.
  final WindowedPager _pager = WindowedPager(pageSize: 10, maxWindow: 30);
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _pager.attach(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pager.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final entitiesAsync = ref.watch(entitiesStreamProvider);
    final eventTypesAsync = ref.watch(eventTypesStreamProvider);
    final enrollmentsAsync = ref.watch(protocolEnrollmentsStreamProvider);
    final appointmentsAsync = ref.watch(appointmentsStreamProvider);
    final workSchedule =
        ref.watch(workScheduleStreamProvider).valueOrNull ?? const WorkSchedule();

    final allEntities = entitiesAsync.valueOrNull ?? const <Entity>[];
    final eventTypes = eventTypesAsync.valueOrNull ?? const <EventType>[];
    final enrollments =
        enrollmentsAsync.valueOrNull ?? const <ProtocolEnrollment>[];
    final appointments = appointmentsAsync.valueOrNull ?? const <Appointment>[];

    final eventTypeById = {for (final et in eventTypes) et.id: et};
    final q = _searchQuery.trim().toLowerCase();
    final entities = q.isEmpty
        ? allEntities
        : allEntities.where((e) {
            final group = eventTypeById[e.defaultEventTypeId];
            return e.name.toLowerCase().contains(q) ||
                (e.phone?.toLowerCase().contains(q) ?? false) ||
                (e.email?.toLowerCase().contains(q) ?? false) ||
                (group?.name.toLowerCase().contains(q) ?? false) ||
                (group?.effectiveCode.toLowerCase().contains(q) ?? false);
          }).toList();
    final enrollmentByEntityId = {for (final p in enrollments) p.entityId: p};
    // Single pass grouping instead of filtering all appointments per card.
    final appointmentsByEntityId = <String, List<Appointment>>{};
    for (final a in appointments) {
      appointmentsByEntityId.putIfAbsent(a.entityId, () => []).add(a);
    }
    final topPadding = MediaQuery.of(context).padding.top + kToolbarHeight + 14;

    final total = entities.length;
    final windowStart = _pager.visibleStart(total);
    final windowEnd = _pager.visibleEnd(total);
    final windowCount = windowEnd - windowStart;
    final hasEarlier = _pager.hasEarlier && windowStart > 0;
    // Slot 0 = section header + search bar, slot 1 = optional "Show earlier".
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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  strings.entitiesHeader,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _searchCtrl,
                  onChanged: (val) {
                    setState(() {
                      _searchQuery = val;
                      _pager.reset();
                    });
                  },
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {
                                _searchQuery = '';
                                _pager.reset();
                              });
                            },
                          )
                        : null,
                    hintText: strings.isPt
                        ? 'Buscar pessoa, grupo, telefone...'
                        : 'Search people, group, phone...',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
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
          if (total == 0) return const SizedBox.shrink();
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
        final entity = entities[globalIndex];
        return _pager.measure(
          globalIndex,
          StaggeredReveal(
            index: globalIndex % _pager.pageSize,
            child: _EntityGlassCard(
              entity: entity,
              eventType: eventTypeById[entity.defaultEventTypeId],
              enrollment: enrollmentByEntityId[entity.id],
              entityAppointments:
                  appointmentsByEntityId[entity.id] ?? const <Appointment>[],
              strings: strings,
              onEdit: () => _showCreateEntityDialog(
                context,
                ref,
                strings,
                eventTypes,
                existing: entity,
              ),
              onDelete: () => _confirmDeleteEntity(
                context,
                ref,
                entity: entity,
                strings: strings,
              ),
              onCreateCustomProtocol: () => _showCustomProtocolWizardDialog(
                context,
                ref,
                entity: entity,
                eventTypes: eventTypes,
                workSchedule: workSchedule,
                existingAppointments: appointments,
                strings: strings,
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> _showCreateEntityDialog(
  BuildContext context,
  WidgetRef ref,
  AppStrings strings,
  List<EventType> eventTypes, {
  Entity? existing,
}) {
  return PersonFormSheet.show(
    context,
    existing: existing,
    initialEventTypes: eventTypes,
  );
}

Future<void> _confirmDeleteEntity(
  BuildContext context,
  WidgetRef ref, {
  required Entity entity,
  required AppStrings strings,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        strings.isPt
            ? 'Excluir "${entity.name}"?'
            : 'Delete "${entity.name}"?',
      ),
      content: Text(
        strings.isPt
            ? 'Isso removerá esta pessoa e todos os agendamentos vinculados a ela do Syncro e do Google Calendar.'
            : 'This will remove this person and all their scheduled appointments from Syncro and Google Calendar.',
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
    if (apt.entityId == entity.id) {
      await syncSvc.deleteAppointmentFromCalendar(apt);
    }
  }
  await repo.deleteEntity(entity.id);
  ref.invalidate(externalCalendarEventsProvider);
  ref.invalidate(calendarConflictsProvider);
}

class _EntityGlassCard extends StatelessWidget {
  final Entity entity;
  final EventType? eventType;
  final ProtocolEnrollment? enrollment;
  final List<Appointment> entityAppointments;
  final AppStrings strings;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onCreateCustomProtocol;

  const _EntityGlassCard({
    required this.entity,
    required this.eventType,
    required this.enrollment,
    required this.entityAppointments,
    required this.strings,
    required this.onEdit,
    required this.onDelete,
    required this.onCreateCustomProtocol,
  });

  @override
  Widget build(BuildContext context) {
    final color = parseHexColor(eventType?.colorHex ?? '#6366F1');
    final initials = entity.name
        .trim()
        .split(' ')
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();

    return GlassContainer(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      borderRadius: 20,
      borderColor: color.withValues(alpha: 0.36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      color,
                      color.withValues(alpha: 0.65),
                    ],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.40),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Text(
                  initials,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entity.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    Text(
                      '${eventType?.name ?? entity.defaultEventTypeId}'
                      '${entity.phone != null ? " • ${entity.phone}" : ""}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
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
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '${entityAppointments.length} ${strings.isPt ? "visitas" : "visits"}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.isPt ? 'Editar Pessoa' : 'Edit Person',
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: onEdit,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: strings.isPt ? 'Excluir Pessoa' : 'Delete Person',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: SyncroColors.coralAlert,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (entity.customAvailabilityOverrides.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: SyncroColors.amberSuggested.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: SyncroColors.amberSuggested.withValues(alpha: 0.38),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.tune_rounded,
                    size: 16,
                    color: SyncroColors.amberSuggested,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${strings.customOverridesLabel}: '
                      '${entity.customAvailabilityOverrides.map((w) => "${strings.weekdayName(w.dayOfWeek, short: true)} ${w.startHour.toString().padLeft(2, '0')}:00–${w.endHour.toString().padLeft(2, '0')}:00").join(", ")}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: SyncroColors.amberSuggested,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Text(
              strings.defaultScheduleLabel,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (enrollment != null) ...[
            const Divider(height: 22),
            Row(
              children: [
                Icon(Icons.science_outlined, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${enrollment!.protocolName} • '
                    '${entityAppointments.length}/${enrollment!.totalVisits} Visits '
                    '(Every ${enrollment!.cadenceDays}d ±${enrollment!.toleranceWindowDays}d)',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: enrollment!.totalVisits > 0
                    ? (entityAppointments.length / enrollment!.totalVisits)
                        .clamp(0.0, 1.0)
                    : 0.0,
                minHeight: 6,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                  label: Text(
                    strings.isPt
                        ? 'Novo Protocolo'
                        : 'New Custom Protocol',
                  ),
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: onCreateCustomProtocol,
                ),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.grid_view_rounded, size: 17),
                  label: Text(strings.viewProtocolRoadmap),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => _showRoadmapModal(context, color),
                ),
              ],
            ),
          ] else ...[
            const Divider(height: 22),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.add_road_rounded, size: 17),
                label: Text(
                  strings.isPt
                      ? 'Criar Protocolo Personalizado'
                      : 'Create Custom Protocol',
                ),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: onCreateCustomProtocol,
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showRoadmapModal(BuildContext context, Color color) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.94,
          builder: (_, scrollController) {
            return ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(28)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(28)),
                    border: Border(
                      top: BorderSide(
                        color: color.withValues(alpha: 0.45),
                        width: 1.4,
                      ),
                    ),
                    color: isDark
                        ? SyncroColors.darkSurface.withValues(alpha: 0.92)
                        : Colors.white.withValues(alpha: 0.94),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 42,
                          height: 4,
                          margin: const EdgeInsets.only(top: 12, bottom: 12),
                          decoration: BoxDecoration(
                            color: (isDark ? Colors.white : Colors.black)
                                .withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 4,
                        ),
                        child: Text(
                          '${entity.name} • ${enrollment?.protocolName ?? ""}',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                      ),
                      // 24-Visit Visual Heatmap Matrix
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (int i = 0; i < entityAppointments.length; i++)
                              Container(
                                width: 32,
                                height: 26,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: color.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  '#${i + 1}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: color,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.builder(
                          controller: scrollController,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          itemCount: entityAppointments.length,
                          itemBuilder: (_, idx) {
                            final apt = entityAppointments[idx];
                            final visitNum = (apt.visitIndex ?? idx) + 1;
                            return ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 14,
                                backgroundColor: color.withValues(alpha: 0.18),
                                foregroundColor: color,
                                child: Text(
                                  '$visitNum',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              title: Text(
                                strings.formatDateHeader(apt.timeRange.start),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                strings.formatTimeRange(apt.timeRange),
                              ),
                              trailing: IconButton(
                                icon: const Icon(
                                  Icons.send_outlined,
                                  size: 18,
                                ),
                                onPressed: () => ConfirmationSheet.show(
                                  context,
                                  appointment: apt,
                                  entity: entity,
                                  eventType: eventType,
                                  strings: strings,
                                ),
                              ),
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
      },
    );
  }
}

Future<void> _showCustomProtocolWizardDialog(
  BuildContext context,
  WidgetRef ref, {
  required Entity entity,
  required List<EventType> eventTypes,
  required WorkSchedule workSchedule,
  required List<Appointment> existingAppointments,
  required AppStrings strings,
}) async {
  if (eventTypes.isEmpty) return;

  final nameCtrl = TextEditingController(
    text: '${entity.name} — ${strings.isPt ? "Protocolo Personalizado" : "Custom Protocol"}',
  );
  String selectedEventTypeId =
      entity.defaultEventTypeId ?? eventTypes.first.id;
  if (!eventTypes.any((et) => et.id == selectedEventTypeId)) {
    selectedEventTypeId = eventTypes.first.id;
  }

  DateTime startDate = DateTime.now().add(const Duration(days: 1));
  int totalVisits = 8;
  int cadenceDays = 7;
  int toleranceDays = 2;

  await showDialog<void>(
    context: context,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setModalState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            title: Row(
              children: [
                const Icon(
                  Icons.science_rounded,
                  color: SyncroColors.clinicalEmerald,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.isPt
                        ? 'Criador de Protocolo Multi-Visitas'
                        : 'Custom Protocol Wizard',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: strings.isPt
                          ? 'Nome do Protocolo'
                          : 'Protocol Roadmap Name',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selectedEventTypeId,
                    decoration: InputDecoration(
                      labelText: strings.isPt
                          ? 'Categoria de Evento'
                          : 'Event Category',
                    ),
                    items: eventTypes
                        .map(
                          (et) => DropdownMenuItem(
                            value: et.id,
                            child: Text(et.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() => selectedEventTypeId = v);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.calendar_today_rounded, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${strings.isPt ? "Início" : "Start"}: ${strings.formatDateHeader(startDate)}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: startDate,
                            firstDate: DateTime.now(),
                            lastDate:
                                DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setModalState(() => startDate = picked);
                          }
                        },
                        child: Text(strings.isPt ? 'Alterar' : 'Change'),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  Text(
                    strings.isPt
                        ? 'Total de Visitas: $totalVisits'
                        : 'Total Visits: $totalVisits',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final count in const [4, 6, 8, 12, 24])
                        ChoiceChip(
                          label: Text('$count'),
                          selected: totalVisits == count,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setModalState(() => totalVisits = count),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    strings.isPt
                        ? 'Cadência (Intervalo): a cada $cadenceDays dias'
                        : 'Cadence (Interval): Every $cadenceDays days',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final cad in const [3, 7, 14, 21, 30])
                        ChoiceChip(
                          label: Text('${cad}d'),
                          selected: cadenceDays == cad,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setModalState(() => cadenceDays = cad),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    strings.isPt
                        ? 'Janela de Tolerância: ±$toleranceDays dia(s)'
                        : 'Tolerance Window: ±$toleranceDays day(s)',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final tol in const [1, 2, 3, 5])
                        ChoiceChip(
                          label: Text('±${tol}d'),
                          selected: toleranceDays == tol,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setModalState(() => toleranceDays = tol),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(strings.cancelAction),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                label: Text(
                  strings.isPt ? 'Gerar Cronograma' : 'Generate Schedule',
                ),
                onPressed: () async {
                  final protocolName = nameCtrl.text.trim().isEmpty
                      ? '${entity.name} Protocol'
                      : nameCtrl.text.trim();
                  final eventType = eventTypes
                      .firstWhere((et) => et.id == selectedEventTypeId);

                  final enrollmentId =
                      'proto_${entity.id}_${DateTime.now().millisecondsSinceEpoch}';
                  final enrollment = ProtocolEnrollment(
                    id: enrollmentId,
                    entityId: entity.id,
                    eventTypeId: eventType.id,
                    protocolName: protocolName,
                    startDate: DateTime(
                      startDate.year,
                      startDate.month,
                      startDate.day,
                    ),
                    totalVisits: totalVisits,
                    cadenceDays: cadenceDays,
                    toleranceWindowDays: toleranceDays,
                  );

                  final busySlots = existingAppointments
                      .where((a) => a.status != AppointmentStatus.cancelled)
                      .map((a) => a.timeRange)
                      .toList();

                  final generatedAppointments =
                      ProtocolCascadeService.generateInitialSequence(
                    enrollment: enrollment,
                    eventType: eventType,
                    workSchedule: workSchedule,
                    entity: entity,
                    busySlots: busySlots,
                  );

                  final repo = ref.read(schedulingRepositoryProvider);
                  await repo.upsertProtocolEnrollment(enrollment);
                  if (generatedAppointments.isNotEmpty) {
                    await repo.upsertAppointmentsBatch(generatedAppointments);
                  }

                  if (ctx.mounted) {
                    Navigator.of(ctx).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          strings.isPt
                              ? 'Protocolo "$protocolName" criado com ${generatedAppointments.length} visitas sem colisões!'
                              : 'Created "$protocolName" with ${generatedAppointments.length} collision-free visits!',
                        ),
                      ),
                    );
                  }
                },
              ),
            ],
          );
        },
      );
    },
  );
}
