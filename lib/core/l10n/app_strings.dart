import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../features/scheduling/domain/models/time_range.dart';

/// Supported application languages.
enum AppLanguage {
  en('en', 'English (US)'),
  ptBr('pt_BR', 'Português (Brasil)');

  final String code;
  final String label;
  const AppLanguage(this.code, this.label);
}

/// Holds the active language selection (EN or PT-BR).
final appLanguageProvider = StateProvider<AppLanguage>((ref) {
  return AppLanguage.en;
});

/// Holds whether times are formatted in 24-hour (`19:00`) or 12-hour (`7:00 PM`) style.
final use24HourFormatProvider = StateProvider<bool>((ref) {
  return true;
});

/// Tone presets for WhatsApp, SMS, and Email confirmation messages.
enum MessageTone {
  friendly,
  clinical,
  reminder,
  custom,
}

/// Active default message tone selected by the user.
final activeMessageToneProvider = StateProvider<MessageTone>((ref) {
  return MessageTone.friendly;
});

/// Optional user-defined custom message template with `{name}`, `{category}`,
/// `{date}`, `{time}`, and `{visit}` placeholders.
final customMessageTemplateProvider = StateProvider<String?>((ref) {
  return null;
});

/// Localization dictionary and date/time formatter for English and Portuguese (pt-BR).
class AppStrings {
  final AppLanguage language;
  final bool use24Hour;

  const AppStrings({
    required this.language,
    this.use24Hour = true,
  });

  bool get isPt => language == AppLanguage.ptBr;

  // Navigation Tabs
  String get tabAgenda => isPt ? 'Agenda' : 'Agenda';
  String get tabEventTypes => isPt ? 'Grupos' : 'Groups';
  String get tabEntities => isPt ? 'Pessoas' : 'People';
  String get tabScheduler => isPt ? 'Motor' : 'Scheduler';
  String get tabSettings => isPt ? 'Ajustes' : 'Settings';

  // App Bar & Global Actions
  String get appTitle => 'Syncro';
  String get quickScheduleButton => isPt ? 'Agendar' : 'Schedule';
  String get syncCalendarsTooltip => isPt
      ? 'Sincronizar com Calendários do Dispositivo'
      : 'Sync with Device Calendars';

  // Agenda Screen
  String get allFilter => isPt ? 'Todos' : 'All';
  String get viewTimeline => isPt ? 'Linha do Tempo' : 'Timeline';
  String get viewMonth => isPt ? 'Mês' : 'Month';
  String get viewWeek => isPt ? 'Semana' : 'Week';
  String get todayButton => isPt ? 'Hoje' : 'Today';
  String get noAppointmentsForSelectedDay => isPt
      ? 'Nenhum agendamento marcado para esta data.'
      : 'No appointments scheduled for this date.';
  String get confirmedLabel => isPt ? 'Confirmado' : 'Confirmed';
  String get suggestedLabel => isPt ? 'Sugerido' : 'Suggested';
  String get completedLabel => isPt ? 'Concluído' : 'Completed';
  String get cancelledLabel => isPt ? 'Cancelado' : 'Cancelled';
  String get totalAppointmentsLabel => isPt ? 'Total' : 'Total';
  String get noAppointmentsFound => isPt
      ? 'Nenhum agendamento encontrado para este filtro.'
      : 'No appointments found for this filter.';
  String get confirmAction => isPt ? 'Confirmar' : 'Confirm';
  String get shareAction => isPt ? 'Mensagem' : 'Share';
  String get editAppointmentAction =>
      isPt ? 'Editar e Remarcar' : 'Edit & Reschedule';
  String get syncedBadge => isPt ? 'Sincronizado' : 'Synced';
  String get syncingBadge => isPt ? 'Sincronizando' : 'Syncing';
  String conflictsBadge(int count) => isPt
      ? '$count conflito${count == 1 ? '' : 's'}'
      : '$count conflict${count == 1 ? '' : 's'}';
  String get syncErrorBadge => isPt ? 'Sem sync' : 'Offline';
  String get localCalendarBadge => 'Local';
  String get connectCalendarBadge => isPt ? 'Conectar' : 'Connect';
  String get editAppointmentTitle =>
      isPt ? 'Detalhes e Remarcação' : 'Appointment Details & Reschedule';
  String get appointmentDateLabel =>
      isPt ? 'Data do Agendamento' : 'Appointment Date';
  String get appointmentTimeLabel => isPt ? 'Horário' : 'Time Window';
  String get statusLabel =>
      isPt ? 'Status do Agendamento' : 'Appointment Status';
  String get saveChangesButton =>
      isPt ? 'Salvar Alterações' : 'Save Changes';
  String get rescheduleSuccess => isPt
      ? 'Agendamento remarcado e sincronizado com sucesso!'
      : 'Appointment rescheduled and synced successfully!';
  String get deleteAppointmentButton =>
      isPt ? 'Excluir Agendamento' : 'Delete Appointment';
  String get confirmDeleteTitle =>
      isPt ? 'Excluir Agendamento?' : 'Delete Appointment?';
  String get confirmDeleteMessage => isPt
      ? 'Tem certeza de que deseja excluir este agendamento? Ele será removido também do calendário do dispositivo.'
      : 'Are you sure you want to delete this appointment? It will also be removed from your device calendar.';
  String get deleteSuccess =>
      isPt ? 'Agendamento excluído!' : 'Appointment deleted!';
  String statusUpdated(String statusName) =>
      isPt ? 'Status atualizado para $statusName' : 'Status updated to $statusName';
  String get cancelAction => isPt ? 'Cancelar' : 'Cancel';
  String get deleteAction => isPt ? 'Excluir' : 'Delete';
  String get resolveConflictAction =>
      isPt ? 'Resolver Conflito de Agenda' : 'Resolve Calendar Conflict';
  String get conflictBadgeLabel =>
      isPt ? 'Conflito Detectado' : 'Conflict Detected';

  // Option 4: Data Management & Backup
  String get dataManagementSectionTitle =>
      isPt ? 'Gestão de Dados e Backup' : 'Data Management & Backup';
  String get exportJsonLabel =>
      isPt ? 'Exportar Backup Completo (JSON)' : 'Export Full Backup (JSON)';
  String get exportJsonSubtitle => isPt
      ? 'Horários, preferências, protocolos, pessoas, grupos e agendamentos'
      : 'Work hours, preferences, protocols, people, groups & appointments';
  String get exportIcsLabel =>
      isPt ? 'Exportar Calendário Padrão (.ics)' : 'Export Standard Calendar (.ics)';
  String get exportIcsSubtitle => isPt
      ? 'Formato iCalendar (RFC 5545) compatível com Google/Apple'
      : 'iCalendar RFC 5545 format compatible with Google/Apple';
  String get importJsonLabel =>
      isPt ? 'Restaurar Backup (.json / .ics)' : 'Restore Backup (.json / .ics)';
  String get importJsonSubtitle => isPt
      ? 'Importar de arquivo do celular/Drive ou colar texto'
      : 'Import from device/Drive file or paste text';
  String get copyJsonAction => isPt ? 'Exportar' : 'Export';
  String get copyIcsAction => isPt ? 'Exportar .ICS' : 'Export .ICS';
  String get pasteAndImportAction => isPt ? 'Restaurar' : 'Restore';
  String get exportPreviewTitle =>
      isPt ? 'Pré-visualização do Arquivo' : 'File Export Preview';
  String get importBackupDialogTitle =>
      isPt ? 'Restaurar Dados (.json / .ics)' : 'Restore Data (.json / .ics)';
  String get importConfirmWarning => isPt
      ? 'Aviso: Restaurar substituirá os dados atuais. Deseja prosseguir?'
      : 'Warning: Restoring will overwrite existing database records. Do you wish to continue?';
  String get importSuccessBanner =>
      isPt ? 'Backup restaurado com sucesso!' : 'Backup restored successfully!';
  String get importErrorBanner => isPt
      ? 'Falha ao processar o arquivo de backup. Formato inválido.'
      : 'Failed to parse backup payload. Invalid format.';
  String get copiedToClipboard =>
      isPt ? 'Copiado para a área de transferência!' : 'Copied to clipboard!';

  // Windowed Lazy Loading (all lists)
  String loadMoreLabel(int remaining) => isPt
      ? 'Carregar mais ($remaining restantes)'
      : 'Load more ($remaining remaining)';
  String showEarlierLabel(int hidden) => isPt
      ? 'Mostrar anteriores ($hidden ocultos)'
      : 'Show earlier ($hidden hidden)';
  String windowRangeLabel(int from, int to, int total) =>
      isPt ? 'Exibindo $from–$to de $total' : 'Showing $from–$to of $total';
  String get endOfListLabel => isPt ? 'Fim da lista' : 'End of list';

  // Groups Screen
  String get eventTypesHeader => isPt
      ? 'Grupos e Regras de Agendamento'
      : 'Groups & Scheduling Rules';
  String get newEventTypeButton =>
      isPt ? 'Novo Grupo' : 'New Group';
  String get workHoursOnlyLabel =>
      isPt ? 'Apenas Horário Comercial' : 'Work Hours Only';
  String get outsideWorkHoursLabel =>
      isPt ? 'Fora do Expediente (Pessoal)' : 'Outside Work Hours';
  String get bothFlexibleLabel =>
      isPt ? 'Flexível (Qualquer Horário)' : 'Flexible (Any Time)';
  String get instantAutoLabel =>
      isPt ? 'Auto-Agendamento Instantâneo' : 'Instant Auto-Schedule';
  String get suggestTopRankedLabel =>
      isPt ? 'Revisão de Sugestões' : 'Suggestion Review';
  String get durationLabel => isPt ? 'Duração' : 'Duration';
  String get buffersLabel => isPt ? 'Margens (Buffer)' : 'Buffers';
  String get allowedWindowsLabel =>
      isPt ? 'Janelas Permitidas' : 'Allowed Windows';
  String get subCalendarProvisioned =>
      isPt ? 'Sub-calendário dedicado ativo' : 'Dedicated sub-calendar linked';
  String get subCalendarPending => isPt
      ? 'Sub-calendário será criado ao sincronizar'
      : 'Sub-calendar created on next sync';

  // People Screen
  String get entitiesHeader => isPt
      ? 'Pessoas, Amigos e Pacientes'
      : 'People, Friends & Patients';
  String get newEntityButton => isPt ? 'Nova Pessoa' : 'New Person';
  String get customOverridesLabel =>
      isPt ? 'Restrição Personalizada' : 'Availability Override';
  String get defaultScheduleLabel => isPt
      ? 'Segue regras padrão do grupo'
      : 'Follows default Group rules';
  String get viewProtocolRoadmap =>
      isPt ? 'Ver Protocolo (24 Visitas)' : 'View Protocol Roadmap (24 Visits)';

  // Smart Scheduler & Cascade Screen
  String get slotFinderTab =>
      isPt ? 'Buscador de Horários' : 'Smart Slot Finder';
  String get cascadeManagerTab =>
      isPt ? 'Cascata de Protocolo' : 'Protocol Cascade';
  String get findOptimalSlotsButton =>
      isPt ? 'Calcular Horários Livres' : 'Find Collision-Free Slots';
  String get bookSlotButton => isPt ? 'Agendar' : 'Book Slot';
  String get delayVisitAndCascadeButton => isPt
      ? 'Adiar Visita e Recalcular Cascata'
      : 'Delay Visit & Recalculate Cascade';
  String get cascadeSuccessBanner => isPt
      ? 'Cascata aplicada! Visitas seguintes foram recalculadas sem colisões.'
      : 'Cascade applied! Downstream visits recalculated without collisions.';

  // Settings Screen
  String get appearanceSectionTitle =>
      isPt ? 'Aparência e Tema Visual' : 'Visual Appearance & Theme';
  String get darkGlassThemeLabel =>
      isPt ? 'Obsidian Dark (Glass)' : 'Obsidian Dark (Glass)';
  String get lightGlassThemeLabel => isPt ? 'Luminous Light' : 'Luminous Light';
  String get languageSectionTitle =>
      isPt ? 'Idioma e Formato de Hora' : 'Language & Time Format';
  String get use24HourLabel =>
      isPt ? 'Formato 24 horas (19:00)' : '24-Hour Time Format (19:00)';
  String get workScheduleSectionTitle =>
      isPt ? 'Expediente de Trabalho' : 'Primary Work Schedule';
  String get workHoursRangeLabel =>
      isPt ? 'Horário de Trabalho' : 'Working Hours';
  String get connectedCalendarsSectionTitle => isPt
      ? 'Calendários Conectados no Dispositivo'
      : 'Connected Device Calendars';
  String get syncNowButton =>
      isPt ? 'Sincronizar Agora' : 'Sync All Confirmed Appointments';
  String get startFreshButton =>
      isPt ? 'Limpar Todos os Dados' : 'Clear All Data';
  String get startFreshConfirmTitle =>
      isPt ? 'Limpar Todos os Dados?' : 'Clear All Data?';
  String get startFreshConfirmMessage => isPt
      ? 'Isso apagará todos os agendamentos, protocolos, pessoas e grupos salvos no Syncro.'
      : 'This will permanently remove all appointments, protocols, people, and groups saved in Syncro.';
  String get startFreshSuccess =>
      isPt ? 'Todos os dados foram limpos.' : 'All data cleared.';
  String get swipeToConfirmHint =>
      isPt ? 'Deslize para confirmar →' : 'Swipe right to confirm →';
  String get allDatesLabel => isPt ? 'Todas as Datas' : 'All Dates';

  // Weekday Names
  String get clearFilter => isPt ? 'Limpar Filtro' : 'Clear Filter';
  String get viewAll => isPt ? 'Ver Todos' : 'View All';

  String monthName(int month, {bool short = false}) {
    if (isPt) {
      const ptMonths = [
        '',
        'Janeiro',
        'Fevereiro',
        'Março',
        'Abril',
        'Maio',
        'Junho',
        'Julho',
        'Agosto',
        'Setembro',
        'Outubro',
        'Novembro',
        'Dezembro',
      ];
      const ptShort = [
        '',
        'Jan',
        'Fev',
        'Mar',
        'Abr',
        'Mai',
        'Jun',
        'Jul',
        'Ago',
        'Set',
        'Out',
        'Nov',
        'Dez',
      ];
      return (month >= 1 && month <= 12)
          ? (short ? ptShort[month] : ptMonths[month])
          : '';
    } else {
      const enMonths = [
        '',
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ];
      const enShort = [
        '',
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec',
      ];
      return (month >= 1 && month <= 12)
          ? (short ? enShort[month] : enMonths[month])
          : '';
    }
  }

  String weekdayName(int weekday, {bool short = false}) {
    if (isPt) {
      const fullPt = {
        DateTime.monday: 'Segunda-feira',
        DateTime.tuesday: 'Terça-feira',
        DateTime.wednesday: 'Quarta-feira',
        DateTime.thursday: 'Quinta-feira',
        DateTime.friday: 'Sexta-feira',
        DateTime.saturday: 'Sábado',
        DateTime.sunday: 'Domingo',
      };
      const shortPt = {
        DateTime.monday: 'Seg',
        DateTime.tuesday: 'Ter',
        DateTime.wednesday: 'Qua',
        DateTime.thursday: 'Qui',
        DateTime.friday: 'Sex',
        DateTime.saturday: 'Sáb',
        DateTime.sunday: 'Dom',
      };
      return (short ? shortPt[weekday] : fullPt[weekday]) ?? '';
    } else {
      const fullEn = {
        DateTime.monday: 'Monday',
        DateTime.tuesday: 'Tuesday',
        DateTime.wednesday: 'Wednesday',
        DateTime.thursday: 'Thursday',
        DateTime.friday: 'Friday',
        DateTime.saturday: 'Saturday',
        DateTime.sunday: 'Sunday',
      };
      const shortEn = {
        DateTime.monday: 'Mon',
        DateTime.tuesday: 'Tue',
        DateTime.wednesday: 'Wed',
        DateTime.thursday: 'Thu',
        DateTime.friday: 'Fri',
        DateTime.saturday: 'Sat',
        DateTime.sunday: 'Sun',
      };
      return (short ? shortEn[weekday] : fullEn[weekday]) ?? '';
    }
  }

  String formatDateHeader(DateTime date) {
    final dayName = weekdayName(date.weekday);
    final shortMonth = monthName(date.month, short: true);
    if (isPt) {
      return '$dayName, ${date.day} de ${shortMonth.toLowerCase()}, ${date.year}';
    }
    return '$dayName, $shortMonth ${date.day}, ${date.year}';
  }

  String formatShortDate(DateTime date) {
    final wd = weekdayName(date.weekday, short: true);
    if (isPt) {
      final dd = date.day.toString().padLeft(2, '0');
      final mm = date.month.toString().padLeft(2, '0');
      return '$dd/$mm/${date.year} ($wd)';
    }
    return '$wd, ${monthName(date.month, short: true)} ${date.day}, ${date.year}';
  }

  String formatTime(DateTime time) {
    if (use24Hour) {
      final hh = time.hour.toString().padLeft(2, '0');
      final mm = time.minute.toString().padLeft(2, '0');
      return '$hh:$mm';
    } else {
      return DateFormat('h:mm a').format(time);
    }
  }

  String formatTimeRange(TimeRange range) {
    return '${formatTime(range.start)} – ${formatTime(range.end)}';
  }

  String defaultCustomTemplate() {
    if (isPt) {
      return 'Olá {name}! Seu agendamento de "{category}{visit}" está confirmado para {date}, das {time}. Por favor, responda para confirmar!';
    } else {
      return 'Hi {name}! Your "{category}{visit}" appointment is scheduled for {date} at {time}. Please reply to confirm!';
    }
  }

  String buildConfirmationMessage({
    required String participantName,
    required String eventTypeName,
    required TimeRange timeRange,
    int? visitNumber,
    String? location,
    String? notes,
    MessageTone tone = MessageTone.friendly,
    String? customTemplate,
  }) {
    final dateStr = formatDateHeader(timeRange.start);
    final timeStr = formatTimeRange(timeRange);
    final visitTag = visitNumber != null
        ? (isPt ? ' (Visita #$visitNumber)' : ' (Visit #$visitNumber)')
        : '';
    final cleanLocation = location?.trim() ?? '';
    final cleanNotes = notes?.trim() ?? '';

    if (tone == MessageTone.custom &&
        customTemplate != null &&
        customTemplate.trim().isNotEmpty) {
      return customTemplate
          .replaceAll('{name}', participantName)
          .replaceAll('{category}', eventTypeName)
          .replaceAll('{date}', dateStr)
          .replaceAll('{time}', timeStr)
          .replaceAll('{visit}', visitTag)
          .replaceAll('{location}', cleanLocation)
          .replaceAll('{notes}', cleanNotes);
    }

    final locationSuffix = cleanLocation.isNotEmpty
        ? '\n${isPt ? "Local" : "Location"}: $cleanLocation'
        : '';

    switch (tone) {
      case MessageTone.clinical:
        if (isPt) {
          return 'Prezado(a) $participantName, confirmamos sua sessão clínica de '
              '"$eventTypeName$visitTag" para $dateStr, das $timeStr. '
              'Recomendamos chegar com 10 minutos de antecedência. Confirme o recebimento.$locationSuffix';
        } else {
          return 'Dear $participantName, this is a confirmation for your clinical session '
              '"$eventTypeName$visitTag" on $dateStr ($timeStr). '
              'Please arrive 10 minutes early and reply to confirm attendance.$locationSuffix';
        }
      case MessageTone.reminder:
        if (isPt) {
          return 'Lembrete Syncro: $eventTypeName$visitTag com $participantName — $dateStr ($timeStr).$locationSuffix';
        } else {
          return 'Syncro Reminder: $eventTypeName$visitTag with $participantName — $dateStr ($timeStr).$locationSuffix';
        }
      case MessageTone.friendly:
      case MessageTone.custom:
        if (isPt) {
          return 'Olá $participantName! Seu agendamento de "$eventTypeName$visitTag" '
              'está marcado para $dateStr, das $timeStr. Até lá!$locationSuffix';
        } else {
          return 'Hi $participantName! Your "$eventTypeName$visitTag" appointment '
              'is scheduled for $dateStr at $timeStr. Please reply to confirm!$locationSuffix';
        }
    }
  }
}

/// Reactive provider supplying the localized [AppStrings] instance.
final appStringsProvider = Provider<AppStrings>((ref) {
  final lang = ref.watch(appLanguageProvider);
  final use24h = ref.watch(use24HourFormatProvider);
  return AppStrings(language: lang, use24Hour: use24h);
});
