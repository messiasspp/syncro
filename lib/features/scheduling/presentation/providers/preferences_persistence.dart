import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/syncro_theme.dart';
import 'scheduling_providers.dart';

/// Keys used to persist user UI & scheduling preferences in SQLite (`app_preferences`).
class AppPreferenceKeys {
  static const String themeMode = 'theme_mode';
  static const String appLanguage = 'app_language';
  static const String use24HourFormat = 'use_24_hour_format';
  static const String reminderLeadMinutes = 'reminder_lead_minutes';
  static const String selectedPrimaryCalendarId =
      'selected_primary_calendar_id';
  static const String showExternalEventsInAgenda =
      'show_external_events_in_agenda';
  static const String activeMessageTone = 'active_message_tone';
  static const String customMessageTemplate = 'custom_message_template';
}

/// Hydrates all user preference `StateProvider`s from [SchedulingRepository] on
/// startup (with first-launch system locale detection when no language is saved)
/// and writes subsequent user changes back transparently.
final preferencesHydrationProvider = FutureProvider<void>((ref) async {
  final repo = ref.watch(schedulingRepositoryProvider);

  var disposed = false;
  ref.onDispose(() => disposed = true);

  var isHydrating = false;
  final dirtyKeys = <String>{};

  void listenAndPersist<T>(
    StateProvider<T> provider,
    String key,
    String? Function(T value) serialize,
  ) {
    ref.listen<T>(provider, (_, next) {
      if (isHydrating) return;
      dirtyKeys.add(key);
      unawaited(repo.setPreference(key, serialize(next)));
    });
  }

  listenAndPersist<ThemeMode>(
    themeModeProvider,
    AppPreferenceKeys.themeMode,
    (v) => v.name,
  );
  listenAndPersist<AppLanguage>(
    appLanguageProvider,
    AppPreferenceKeys.appLanguage,
    (v) => v.name,
  );
  listenAndPersist<bool>(
    use24HourFormatProvider,
    AppPreferenceKeys.use24HourFormat,
    (v) => v ? 'true' : 'false',
  );
  listenAndPersist<int>(
    reminderLeadMinutesProvider,
    AppPreferenceKeys.reminderLeadMinutes,
    (v) => v.toString(),
  );
  listenAndPersist<String?>(
    selectedPrimaryCalendarIdProvider,
    AppPreferenceKeys.selectedPrimaryCalendarId,
    (v) => (v == null || v.trim().isEmpty) ? null : v,
  );
  listenAndPersist<bool>(
    showExternalEventsInAgendaProvider,
    AppPreferenceKeys.showExternalEventsInAgenda,
    (v) => v ? 'true' : 'false',
  );
  listenAndPersist<MessageTone>(
    activeMessageToneProvider,
    AppPreferenceKeys.activeMessageTone,
    (v) => v.name,
  );
  listenAndPersist<String?>(
    customMessageTemplateProvider,
    AppPreferenceKeys.customMessageTemplate,
    (v) => (v == null || v.trim().isEmpty) ? null : v.trim(),
  );

  final prefs = await repo.getAllPreferences();
  if (disposed) return;

  isHydrating = true;
  try {
    if (!dirtyKeys.contains(AppPreferenceKeys.themeMode)) {
      final rawTheme = prefs[AppPreferenceKeys.themeMode];
      if (rawTheme != null) {
        final parsed =
            ThemeMode.values.where((m) => m.name == rawTheme).firstOrNull;
        if (parsed != null) {
          ref.read(themeModeProvider.notifier).state = parsed;
        }
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.appLanguage)) {
      final rawLang = prefs[AppPreferenceKeys.appLanguage];
      if (rawLang != null) {
        final parsed =
            AppLanguage.values.where((l) => l.name == rawLang).firstOrNull;
        if (parsed != null) {
          ref.read(appLanguageProvider.notifier).state = parsed;
        }
      } else {
        final localeCode = WidgetsBinding
            .instance.platformDispatcher.locale.languageCode
            .toLowerCase();
        ref.read(appLanguageProvider.notifier).state =
            localeCode == 'pt' ? AppLanguage.ptBr : AppLanguage.en;
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.use24HourFormat)) {
      final raw24h = prefs[AppPreferenceKeys.use24HourFormat];
      if (raw24h == 'true' || raw24h == 'false') {
        ref.read(use24HourFormatProvider.notifier).state = raw24h == 'true';
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.reminderLeadMinutes)) {
      final rawLead = prefs[AppPreferenceKeys.reminderLeadMinutes];
      final parsedLead = rawLead != null ? int.tryParse(rawLead) : null;
      if (parsedLead != null && parsedLead > 0) {
        ref.read(reminderLeadMinutesProvider.notifier).state = parsedLead;
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.selectedPrimaryCalendarId)) {
      final rawCalId = prefs[AppPreferenceKeys.selectedPrimaryCalendarId];
      if (rawCalId != null && rawCalId.trim().isNotEmpty) {
        ref.read(selectedPrimaryCalendarIdProvider.notifier).state = rawCalId;
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.showExternalEventsInAgenda)) {
      final rawShowExt = prefs[AppPreferenceKeys.showExternalEventsInAgenda];
      if (rawShowExt == 'true' || rawShowExt == 'false') {
        ref.read(showExternalEventsInAgendaProvider.notifier).state =
            rawShowExt == 'true';
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.activeMessageTone)) {
      final rawTone = prefs[AppPreferenceKeys.activeMessageTone];
      if (rawTone != null) {
        final parsed =
            MessageTone.values.where((t) => t.name == rawTone).firstOrNull;
        if (parsed != null) {
          ref.read(activeMessageToneProvider.notifier).state = parsed;
        }
      }
    }

    if (!dirtyKeys.contains(AppPreferenceKeys.customMessageTemplate)) {
      final rawTpl = prefs[AppPreferenceKeys.customMessageTemplate];
      if (rawTpl != null && rawTpl.trim().isNotEmpty) {
        ref.read(customMessageTemplateProvider.notifier).state = rawTpl;
      }
    }
  } finally {
    isHydrating = false;
  }
});
