import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/services/device_contact_service.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../domain/models/entity.dart';
import '../../domain/models/event_type.dart';
import '../providers/scheduling_providers.dart';
import 'confirmation_sheet.dart';
import 'day_time_window_editor.dart';
import 'group_form_sheet.dart';

/// Frosted glassmorphic bottom sheet for creating or editing a Person ([Entity]).
class PersonFormSheet extends ConsumerStatefulWidget {
  final Entity? existing;
  final List<EventType>? initialEventTypes;

  const PersonFormSheet({
    super.key,
    this.existing,
    this.initialEventTypes,
  });

  static Future<Entity?> show(
    BuildContext context, {
    Entity? existing,
    List<EventType>? initialEventTypes,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet<Entity>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PersonFormSheet(
        existing: existing,
        initialEventTypes: initialEventTypes,
      ),
    );
  }

  @override
  ConsumerState<PersonFormSheet> createState() => _PersonFormSheetState();
}

class _PersonFormSheetState extends ConsumerState<PersonFormSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _emailCtrl;
  String? _selectedEventTypeId;
  final List<EventType> _createdGroups = <EventType>[];
  late List<DayTimeWindow> _customOverrides;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameCtrl = TextEditingController(text: existing?.name ?? '');
    _phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    _emailCtrl = TextEditingController(text: existing?.email ?? '');
    final initialTypes = widget.initialEventTypes ?? const <EventType>[];
    _selectedEventTypeId = existing?.defaultEventTypeId ??
        (initialTypes.isNotEmpty ? initialTypes.first.id : null);
    _customOverrides = List<DayTimeWindow>.from(
      existing?.customAvailabilityOverrides ?? const [],
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .toList();
    return parts.map((p) => p[0].toUpperCase()).join();
  }

  Future<void> _importFromContacts(AppStrings strings) async {
    HapticFeedback.selectionClick();
    try {
      final picked = await ref.read(deviceContactServiceProvider).pickContact();
      if (picked != null && mounted) {
        if (picked.name.trim().isNotEmpty) {
          _nameCtrl.text = picked.name;
        }
        if (picked.phone != null) {
          _phoneCtrl.text = picked.phone!;
        }
        if (picked.email != null) {
          _emailCtrl.text = picked.email!;
        }
        HapticFeedback.mediumImpact();
        setState(() {});
      }
    } on ContactPermissionDeniedException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.isPt
                ? 'Permissão de contatos negada. Habilite nas configurações do aparelho.'
                : 'Contacts permission denied. Enable it in device settings.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _createNewGroupInline() async {
    final created = await GroupFormSheet.show(context);
    if (created != null && mounted) {
      HapticFeedback.mediumImpact();
      setState(() {
        _createdGroups.removeWhere((g) => g.id == created.id);
        _createdGroups.add(created);
        _selectedEventTypeId = created.id;
      });
    }
  }

  Future<void> _save(AppStrings strings, List<EventType> eventTypes) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _isSaving) return;

    setState(() => _isSaving = true);
    final repo = ref.read(schedulingRepositoryProvider);
    String targetTypeId;
    if (_selectedEventTypeId != null) {
      targetTypeId = _selectedEventTypeId!;
    } else if (eventTypes.isNotEmpty) {
      targetTypeId = eventTypes.first.id;
    } else {
      targetTypeId = 'et_default_general';
      final primaryCal = ref.read(activePrimaryCalendarProvider);
      await repo.upsertEventType(
        EventType(
          id: targetTypeId,
          name: strings.isPt ? 'Geral / Pessoal' : 'General / Personal',
          colorHex: '#6366F1',
          workHoursConstraint: WorkHoursConstraint.bothFlexible,
          minDuration: const Duration(minutes: 45),
          maxDuration: const Duration(minutes: 60),
          calendarMappingId: primaryCal?.id,
        ),
      );
    }

    final entity = Entity(
      id: widget.existing?.id ??
          'entity_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      defaultEventTypeId: targetTypeId,
      phone: _phoneCtrl.text.trim().isEmpty ? null : _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim().isEmpty ? null : _emailCtrl.text.trim(),
      customAvailabilityOverrides: _customOverrides,
    );

    await repo.upsertEntity(entity);
    if (mounted) Navigator.of(context).pop(entity);
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(appStringsProvider);
    final streamTypes = ref.watch(eventTypesStreamProvider).valueOrNull;
    final baseTypes =
        streamTypes ?? widget.initialEventTypes ?? const <EventType>[];
    final eventTypesById = <String, EventType>{
      for (final et in baseTypes) et.id: et,
      for (final et in _createdGroups) et.id: et,
    };
    final eventTypes = eventTypesById.values.toList();

    if (_selectedEventTypeId == null && eventTypes.isNotEmpty) {
      _selectedEventTypeId = eventTypes.first.id;
    }

    final selectedGroup = eventTypes
        .where((et) => et.id == _selectedEventTypeId)
        .firstOrNull;
    final accent = selectedGroup != null
        ? parseHexColor(selectedGroup.colorHex)
        : SyncroColors.electricIndigo;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onSurfaceVariant = Theme.of(context).colorScheme.onSurfaceVariant;
    final isPt = strings.isPt;
    final initials = _initials(_nameCtrl.text);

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
                    padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                accent,
                                accent.withValues(alpha: 0.65),
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: accent.withValues(alpha: 0.42),
                                blurRadius: 14,
                              ),
                            ],
                          ),
                          child: initials.isEmpty
                              ? const Icon(
                                  Icons.person_add_alt_1_rounded,
                                  color: Colors.white,
                                  size: 24,
                                )
                              : Text(
                                  initials,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.existing != null
                                    ? (isPt ? 'Editar Pessoa' : 'Edit Person')
                                    : (isPt ? 'Nova Pessoa' : 'New Person'),
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              Text(
                                selectedGroup != null
                                    ? '${selectedGroup.effectiveCode} • ${selectedGroup.name}'
                                    : (isPt
                                        ? 'Participante e canais de contato'
                                        : 'Participant profile & contact channels'),
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: selectedGroup != null
                                          ? accent
                                          : onSurfaceVariant,
                                      fontWeight: FontWeight.w700,
                                    ),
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
                          // Section 1: Profile & Default Group
                          _SectionLabel(
                            label: isPt ? 'Perfil' : 'Profile',
                          ),
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: () => _importFromContacts(strings),
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(
                                  alpha: isDark ? 0.16 : 0.10,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.40),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.18),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.contact_phone_rounded,
                                      size: 20,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isPt
                                              ? 'Importar Contato Existente'
                                              : 'Select Existing Contact',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          isPt
                                              ? 'Preencher nome, WhatsApp e e-mail da agenda'
                                              : 'Auto-fill name, WhatsApp & email from contacts',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(
                                                color: onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right_rounded,
                                    color: accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _nameCtrl,
                            textCapitalization: TextCapitalization.words,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(
                                Icons.person_outline_rounded,
                                size: 20,
                              ),
                              labelText: isPt ? 'Nome Completo' : 'Full Name',
                              hintText: isPt
                                  ? 'Ex: Ana Silva'
                                  : 'e.g. Alex / Patient 103',
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              _SectionLabel(
                                label: isPt ? 'Grupo Padrão' : 'Default Group',
                              ),
                              const Spacer(),
                              InkWell(
                                onTap: _createNewGroupInline,
                                borderRadius: BorderRadius.circular(10),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.add_rounded,
                                        size: 15,
                                        color: accent,
                                      ),
                                      const SizedBox(width: 3),
                                      Text(
                                        isPt ? 'Novo Grupo' : 'New Group',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: accent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final et in eventTypes)
                                _GroupChoicePill(
                                  eventType: et,
                                  selected: _selectedEventTypeId == et.id,
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(
                                      () => _selectedEventTypeId = et.id,
                                    );
                                  },
                                ),
                              _NewGroupActionPill(
                                label: isPt ? '+ Criar Grupo' : '+ Create Group',
                                accent: accent,
                                onTap: _createNewGroupInline,
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),

                          // Section 2: Contact Channels
                          _SectionLabel(
                            label: isPt
                                ? 'Canais de Contato (1-Toque)'
                                : 'Contact Channels (1-Tap Confirmations)',
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: (isDark
                                      ? SyncroColors.darkSurfaceElevated
                                      : SyncroColors.lightSurfaceElevated)
                                  .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outline
                                    .withValues(alpha: 0.18),
                              ),
                            ),
                            child: Column(
                              children: [
                                TextField(
                                  controller: _phoneCtrl,
                                  keyboardType: TextInputType.phone,
                                  decoration: InputDecoration(
                                    prefixIcon: const Icon(
                                      Icons.phone_outlined,
                                      size: 19,
                                    ),
                                    labelText: isPt
                                        ? 'WhatsApp / Telefone'
                                        : 'WhatsApp / Phone',
                                    hintText: '+55 11 99999-0000',
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _emailCtrl,
                                  keyboardType: TextInputType.emailAddress,
                                  decoration: InputDecoration(
                                    prefixIcon: const Icon(
                                      Icons.alternate_email_rounded,
                                      size: 19,
                                    ),
                                    labelText: 'Email',
                                    hintText: isPt
                                        ? 'contato@exemplo.com'
                                        : 'participant@example.com',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Section 3: Custom Availability Overrides
                          DayTimeWindowEditor(
                            windows: _customOverrides,
                            onChanged: (next) =>
                                setState(() => _customOverrides = next),
                            strings: strings,
                            title: strings.customOverridesLabel,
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
                                : () => _save(strings, eventTypes),
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.person_add_alt_rounded),
                            label: Text(
                              isPt ? 'Salvar Pessoa' : 'Save Person',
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

class _SectionLabel extends StatelessWidget {
  final String label;

  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }
}

class _GroupChoicePill extends StatelessWidget {
  final EventType eventType;
  final bool selected;
  final VoidCallback onTap;

  const _GroupChoicePill({
    required this.eventType,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = parseHexColor(eventType.colorHex);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? color.withValues(alpha: isDark ? 0.25 : 0.14)
              : (isDark
                  ? SyncroColors.darkSurfaceElevated.withValues(alpha: 0.5)
                  : SyncroColors.lightSurfaceElevated.withValues(alpha: 0.65)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? color
                : Theme.of(context).colorScheme.outline.withValues(alpha: 0.22),
            width: selected ? 1.5 : 1.0,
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
                color: color,
                boxShadow: selected
                    ? [BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 6)]
                    : null,
              ),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                '${eventType.effectiveCode} • ${eventType.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected
                      ? color
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewGroupActionPill extends StatelessWidget {
  final String label;
  final Color accent;
  final VoidCallback onTap;

  const _NewGroupActionPill({
    required this.label,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: accent.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_circle_outline_rounded, size: 14, color: accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
