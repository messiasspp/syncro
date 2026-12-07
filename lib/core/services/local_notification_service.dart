import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/scheduling/domain/models/appointment.dart';
import '../../features/scheduling/domain/models/entity.dart';
import '../../features/scheduling/domain/models/event_type.dart';

/// Lightweight native push notification dispatcher backed by Android's
/// `NotificationCompat` over Syncro's native platform channel.
class LocalNotificationService {
  LocalNotificationService._();

  static final LocalNotificationService instance = LocalNotificationService._();

  static const MethodChannel _channel =
      MethodChannel('com.messiasspp.syncro/google_calendar_sync');

  Future<void> requestPermission() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await _channel.invokeMethod<bool>('requestNotificationPermission');
    } on MissingPluginException {
      // Desktop / unit test sandbox
    } catch (_) {}
  }

  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await _channel.invokeMethod<bool>('showLocalNotification', {
        'id': id,
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // Desktop / unit test sandbox
    } catch (_) {}
  }

  /// Derives a positive 31-bit Android notification/request ID per appointment.
  static int reminderIdForAppointment(String appointmentId) =>
      appointmentId.hashCode & 0x7fffffff;

  Future<void> scheduleReminder({
    required int id,
    required DateTime scheduledAt,
    required String title,
    required String body,
  }) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    if (!scheduledAt.isAfter(DateTime.now())) return;
    try {
      await _channel.invokeMethod<bool>('scheduleReminder', {
        'id': id,
        'triggerAtMillis': scheduledAt.millisecondsSinceEpoch,
        'title': title,
        'body': body,
      });
    } on MissingPluginException {
      // Desktop / unit test sandbox
    } catch (_) {}
  }

  Future<void> cancelReminder(int id) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await _channel.invokeMethod<bool>('cancelReminder', {'id': id});
    } on MissingPluginException {
      // Desktop / unit test sandbox
    } catch (_) {}
  }

  /// Returns whether Android allows exact-time reminder alarms (always `true`
  /// on non-Android platforms or below Android 12).
  Future<bool> canScheduleExactAlarms() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('canScheduleExactAlarms') ??
          true;
    } on MissingPluginException {
      return true;
    } catch (_) {
      return true;
    }
  }

  /// Opens the Android system settings screen to grant Exact Alarm access.
  Future<void> openExactAlarmSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('openExactAlarmSettings');
    } on MissingPluginException {
      // Desktop / unit test sandbox
    } catch (_) {}
  }

  /// Synchronizes advance local reminders for upcoming non-cancelled events.
  Future<void> syncUpcomingReminders({
    required List<Appointment> appointments,
    required int leadMinutes,
    required Map<String, EventType> eventTypesById,
    required Map<String, Entity> entitiesById,
  }) async {
    if (leadMinutes <= 0) return;
    final now = DateTime.now();
    for (final apt in appointments) {
      final reminderId = reminderIdForAppointment(apt.id);
      if (apt.status == AppointmentStatus.cancelled ||
          apt.status == AppointmentStatus.completed) {
        await cancelReminder(reminderId);
        continue;
      }
      final triggerAt =
          apt.timeRange.start.subtract(Duration(minutes: leadMinutes));
      if (!triggerAt.isAfter(now)) {
        await cancelReminder(reminderId);
        continue;
      }

      final et = eventTypesById[apt.eventTypeId];
      final entity = entitiesById[apt.entityId];
      final codePrefix = et != null ? '${et.effectiveCode} - ' : '';
      final personName = entity?.name ?? apt.entityId;
      final hh = apt.timeRange.start.hour.toString().padLeft(2, '0');
      final mm = apt.timeRange.start.minute.toString().padLeft(2, '0');
      await scheduleReminder(
        id: reminderId,
        scheduledAt: triggerAt,
        title: 'Syncro • $codePrefix$personName',
        body: 'Starts at $hh:$mm ($leadMinutes min notice)',
      );
    }
  }
}
