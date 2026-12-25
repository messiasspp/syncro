import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import '../../domain/models/external_calendar.dart';
import '../providers/scheduling_providers.dart';
import 'calendar_cleanup_sheet.dart';

/// Frosted glassmorphic bottom sheet for connecting, switching, and syncing
/// with the user's Google Calendar / local device calendar accounts.
class CalendarConnectSheet extends ConsumerWidget {
  const CalendarConnectSheet({super.key});

  static Future<void> show(BuildContext context) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const CalendarConnectSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final strings = ref.watch(appStringsProvider);
    final calendarsAsync = ref.watch(externalCalendarsFutureProvider);
    final activePrimary = ref.watch(activePrimaryCalendarProvider);
    final showExternalInAgenda = ref.watch(showExternalEventsInAgendaProvider);
    final cloudEmail = ref.watch(googleCloudConnectedEmailProvider);
    final eventTypes =
        ref.watch(eventTypesStreamProvider).valueOrNull ?? const [];

    final calendars = calendarsAsync.valueOrNull ?? const <ExternalCalendar>[];
    final userCalendars = calendars
        .where((c) =>
            c.accountName != 'Syncro' &&
            c.accountName != 'Syncro Local' &&
            !c.name.startsWith('Syncro —'))
        .toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.76,
      maxChildSize: 0.94,
      minChildSize: 0.48,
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
                    color:
                        SyncroColors.clinicalEmerald.withValues(alpha: 0.55),
                    width: 1.6,
                  ),
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.24),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: SyncroColors.clinicalEmerald
                              .withValues(alpha: 0.16),
                        ),
                        child: const Icon(
                          Icons.event_available_rounded,
                          color: SyncroColors.clinicalEmerald,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.isPt
                                  ? 'Google Calendar e Agenda Local'
                                  : 'Google & Local Calendar Hub',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w900),
                            ),
                            Text(
                              activePrimary != null
                                  ? (strings.isPt
                                      ? 'Conectado: ${activePrimary.name}'
                                      : 'Connected: ${activePrimary.name}')
                                  : (strings.isPt
                                      ? 'Nenhuma conta detectada'
                                      : 'No calendar account detected'),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: SyncroColors.clinicalEmerald,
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
                  const SizedBox(height: 14),
                  SwitchListTile.adaptive(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    tileColor: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.08),
                    title: Text(
                      strings.isPt
                          ? 'Exibir Eventos do Google Calendar na Agenda'
                          : 'Show Google Calendar Events in Agenda',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      strings.isPt
                          ? 'Mostra seus compromissos reais na Linha do Tempo, Mês e Semana'
                          : 'Displays your real external events in Timeline, Month & Week views',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: showExternalInAgenda,
                    onChanged: (v) async {
                      HapticFeedback.selectionClick();
                      if (!v) {
                        ref
                            .read(showExternalEventsInAgendaProvider.notifier)
                            .state = false;
                        ref.invalidate(externalCalendarEventsProvider);
                        return;
                      }
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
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
                                      ? 'Exibir Eventos do Calendário?'
                                      : 'Show Calendar Events in Syncro?',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          content: Text(
                            strings.isPt
                                ? 'Isso exibirá seus compromissos pessoais de calendários externos diretamente na Agenda do Syncro (Timeline, Mês e Semana). A detecção de conflitos funciona mesmo com esta opção desativada.'
                                : 'This will display your external calendar events directly inside Syncro’s Agenda (Timeline, Month & Week). Conflict detection still works even when this is off.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: Text(strings.cancelAction),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: Text(
                                strings.isPt ? 'Sim, Exibir' : 'Yes, Show',
                              ),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true && context.mounted) {
                        ref
                            .read(showExternalEventsInAgendaProvider.notifier)
                            .state = true;
                        ref.invalidate(externalCalendarEventsProvider);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  _CalendarAccountCard(
                    cloudEmail: cloudEmail,
                    preferredEmail:
                        activePrimary?.accountName ?? activePrimary?.name,
                    strings: strings,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    strings.isPt
                        ? 'Selecionar Conta Principal (Para Novos Agendamentos)'
                        : 'Select Primary Calendar Account (For New Bookings)',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (userCalendars.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.lock_open_rounded),
                        label: Text(
                          strings.isPt
                              ? 'Solicitar Permissão de Calendário'
                              : 'Request Calendar Permission',
                        ),
                        onPressed: () async {
                          await ref
                              .read(calendarClientProvider)
                              .requestPermissions();
                          ref.invalidate(externalCalendarsFutureProvider);
                          ref.invalidate(externalCalendarEventsProvider);
                        },
                      ),
                    )
                  else
                    for (final cal in userCalendars)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: activePrimary?.id == cal.id
                              ? SyncroColors.clinicalEmerald
                                  .withValues(alpha: 0.14)
                              : Colors.transparent,
                          border: Border.all(
                            color: activePrimary?.id == cal.id
                                ? SyncroColors.clinicalEmerald
                                : Theme.of(context).colorScheme.outlineVariant,
                            width: activePrimary?.id == cal.id ? 1.5 : 1.0,
                          ),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: ListTile(
                            dense: true,
                          leading: Icon(
                            activePrimary?.id == cal.id
                                ? Icons.check_circle_rounded
                                : Icons.calendar_today_rounded,
                            color: activePrimary?.id == cal.id
                                ? SyncroColors.clinicalEmerald
                                : null,
                          ),
                          title: Text(
                            cal.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          subtitle: Text(
                            '${cal.accountName ?? "Local"} • ${cal.isReadOnly ? (strings.isPt ? "Somente Leitura" : "Read-Only") : (strings.isPt ? "Leitura e Escrita" : "Read & Write")}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onTap: cal.isReadOnly
                              ? null
                              : () async {
                                  HapticFeedback.mediumImpact();
                                  ref
                                      .read(selectedPrimaryCalendarIdProvider
                                          .notifier)
                                      .state = cal.id;
                                  // Route all existing Groups to this calendar so bookings go straight to Google Calendar
                                  final repo =
                                      ref.read(schedulingRepositoryProvider);
                                  for (final et in eventTypes) {
                                    await repo.upsertEventType(
                                      et.copyWith(calendarMappingId: cal.id),
                                    );
                                  }
                                  ref.invalidate(eventTypesStreamProvider);
                                  ref.invalidate(externalCalendarEventsProvider);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          strings.isPt
                                              ? 'Conta principal definida: ${cal.name}!'
                                              : 'Primary calendar set to ${cal.name}!',
                                        ),
                                      ),
                                    );
                                  }
                                },
                          ),
                        ),
                      ),
                  const Divider(height: 24),
                  FilledButton.icon(
                    icon: const Icon(Icons.sync_rounded),
                    label: Text(
                      strings.isPt
                          ? 'Sincronizar Calendários Agora'
                          : 'Sync Calendars Now',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () async {
                      HapticFeedback.mediumImpact();
                      // Ensure existing Groups without a mapping use the primary calendar
                      if (activePrimary != null) {
                        final repo = ref.read(schedulingRepositoryProvider);
                        for (final et in eventTypes) {
                          if (et.calendarMappingId == null) {
                            await repo.upsertEventType(
                              et.copyWith(calendarMappingId: activePrimary.id),
                            );
                          }
                        }
                      }
                      final result = await runTrackedCalendarSync(ref);
                      ref.invalidate(externalCalendarsFutureProvider);
                      ref.invalidate(externalCalendarEventsProvider);
                      ref.invalidate(calendarConflictsProvider);
                      if (context.mounted) {
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Synced: ${result.pushedAppointmentsCount} pushed, '
                              '${result.updatedAppointmentsCount} updated.',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    icon: const Icon(
                      Icons.delete_sweep_rounded,
                      size: 18,
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SyncroColors.amberSuggested,
                      side: BorderSide(
                        color:
                            SyncroColors.amberSuggested.withValues(alpha: 0.55),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    label: Text(
                      strings.isPt
                          ? 'Limpar Calendários e Eventos do Syncro'
                          : 'Clean Syncro Calendars & Events',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      CalendarCleanupSheet.show(context);
                    },
                  ),
                ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CalendarAccountCard extends ConsumerStatefulWidget {
  final String? cloudEmail;
  final String? preferredEmail;
  final AppStrings strings;

  const _CalendarAccountCard({
    required this.cloudEmail,
    required this.preferredEmail,
    required this.strings,
  });

  @override
  ConsumerState<_CalendarAccountCard> createState() =>
      _CalendarAccountCardState();
}

class _CalendarAccountCardState extends ConsumerState<_CalendarAccountCard> {
  bool _isBusy = false;

  Future<void> _autoProvisionAndSync() async {
    final strings = widget.strings;
    final syncService = ref.read(calendarSyncServiceProvider);
    final defaultId = await syncService.ensureDefaultSyncroCalendar();
    if (defaultId != null) {
      ref.read(selectedPrimaryCalendarIdProvider.notifier).state = defaultId;
    }
    await runTrackedCalendarSync(ref);
    ref.invalidate(externalCalendarsFutureProvider);
    ref.invalidate(externalCalendarEventsProvider);
    ref.invalidate(eventTypesStreamProvider);
    ref.invalidate(calendarConflictsProvider);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            strings.isPt
                ? 'Conta conectada! Calendário "Syncro" sincronizado automaticamente.'
                : 'Account connected! "Syncro" calendar synced automatically.',
          ),
        ),
      );
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isBusy) return;
    HapticFeedback.mediumImpact();
    setState(() => _isBusy = true);
    try {
      final cloudSvc = ref.read(googleCloudCalendarServiceProvider);
      final email = await cloudSvc.signInInteractive(
        preferredEmail: widget.preferredEmail,
      );
      if (email != null) {
        ref.read(googleCloudConnectedEmailProvider.notifier).state = email;
        await _autoProvisionAndSync();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.strings.isPt
                  ? 'Não foi possível entrar com o Google. Tente novamente.'
                  : 'Could not sign in with Google. Please try again.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _connectAppleCalendar() async {
    if (_isBusy) return;
    HapticFeedback.mediumImpact();
    setState(() => _isBusy = true);
    try {
      final granted = await ref.read(calendarClientProvider).requestPermissions();
      if (!granted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                widget.strings.isPt
                    ? 'Permissão do Apple Calendar negada nos Ajustes.'
                    : 'Apple Calendar permission was denied in Settings.',
              ),
            ),
          );
        }
        return;
      }
      await runTrackedCalendarSync(ref);
      ref.invalidate(externalCalendarsFutureProvider);
      ref.invalidate(externalCalendarEventsProvider);
      ref.invalidate(calendarConflictsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.strings.isPt
                  ? 'Apple Calendar conectado e sincronizado!'
                  : 'Apple Calendar connected and synced!',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = widget.strings;
    final cloudEmail = widget.cloudEmail;
    final isConnected = cloudEmail != null;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: (isConnected
                ? SyncroColors.clinicalEmerald
                : SyncroColors.electricIndigo)
            .withValues(alpha: 0.10),
        border: Border.all(
          color: (isConnected
                  ? SyncroColors.clinicalEmerald
                  : SyncroColors.electricIndigo)
              .withValues(alpha: 0.42),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isConnected
                    ? Icons.cloud_done_rounded
                    : Icons.account_circle_outlined,
                color: isConnected
                    ? SyncroColors.clinicalEmerald
                    : SyncroColors.electricIndigo,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isConnected
                      ? 'Google Calendar'
                      : (strings.isPt
                          ? 'Conectar Conta de Calendário'
                          : 'Connect Calendar Account'),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isConnected)
                OutlinedButton(
                  onPressed: _isBusy
                      ? null
                      : () async {
                          await ref
                              .read(googleCloudCalendarServiceProvider)
                              .signOut();
                          ref
                              .read(googleCloudConnectedEmailProvider.notifier)
                              .state = null;
                          ref.invalidate(externalCalendarsFutureProvider);
                        },
                  child: Text(strings.isPt ? 'Sair' : 'Sign out'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (isConnected) ...[
            Text(
              cloudEmail,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: SyncroColors.clinicalEmerald,
              ),
            ),
            const SizedBox(height: 3),
          ],
          Text(
            isConnected
                ? (strings.isPt
                    ? 'Sincronização automática ativa no calendário "Syncro".'
                    : 'Auto-syncing with your "Syncro" calendar.')
                : (strings.isPt
                    ? 'Entre para criar e sincronizar automaticamente o calendário "Syncro" na sua conta.'
                    : 'Sign in to automatically create and sync your "Syncro" calendar.'),
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
          if (!isConnected) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: _isBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.login_rounded, size: 17),
                label: Text(
                  strings.isPt ? 'Entrar com Google' : 'Sign in with Google',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _isBusy ? null : _signInWithGoogle,
              ),
            ),
            if (!kIsWeb && Platform.isIOS) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.apple_rounded, size: 18),
                  label: Text(
                    strings.isPt
                        ? 'Conectar Apple Calendar'
                        : 'Connect Apple Calendar',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _isBusy ? null : _connectAppleCalendar,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
