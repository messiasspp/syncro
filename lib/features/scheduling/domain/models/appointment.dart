import 'time_range.dart';

enum AppointmentStatus {
  suggested,
  confirmed,
  completed,
  cancelled,
}

/// A scheduled or proposed calendar appointment.
class Appointment {
  final String id;
  final String entityId;
  final String eventTypeId;
  final TimeRange timeRange;
  final AppointmentStatus status;
  final int? visitIndex;
  final String? protocolEnrollmentId;
  final String? externalCalendarEventId;
  final String? location;
  final String? notes;

  const Appointment({
    required this.id,
    required this.entityId,
    required this.eventTypeId,
    required this.timeRange,
    this.status = AppointmentStatus.suggested,
    this.visitIndex,
    this.protocolEnrollmentId,
    this.externalCalendarEventId,
    this.location,
    this.notes,
  });

  Appointment copyWith({
    String? id,
    String? entityId,
    String? eventTypeId,
    TimeRange? timeRange,
    AppointmentStatus? status,
    int? visitIndex,
    String? protocolEnrollmentId,
    String? externalCalendarEventId,
    bool clearExternalCalendarEventId = false,
    String? location,
    bool clearLocation = false,
    String? notes,
    bool clearNotes = false,
  }) {
    return Appointment(
      id: id ?? this.id,
      entityId: entityId ?? this.entityId,
      eventTypeId: eventTypeId ?? this.eventTypeId,
      timeRange: timeRange ?? this.timeRange,
      status: status ?? this.status,
      visitIndex: visitIndex ?? this.visitIndex,
      protocolEnrollmentId: protocolEnrollmentId ?? this.protocolEnrollmentId,
      externalCalendarEventId: clearExternalCalendarEventId
          ? null
          : (externalCalendarEventId ?? this.externalCalendarEventId),
      location: clearLocation ? null : (location ?? this.location),
      notes: clearNotes ? null : (notes ?? this.notes),
    );
  }
}
