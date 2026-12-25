import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/domain/models/appointment.dart';
import 'package:syncro/features/scheduling/domain/models/entity.dart';
import 'package:syncro/features/scheduling/domain/models/event_type.dart';
import 'package:syncro/features/scheduling/domain/models/protocol_enrollment.dart';
import 'package:syncro/features/scheduling/domain/models/time_range.dart';
import 'package:syncro/features/scheduling/domain/models/work_schedule.dart';
import 'package:syncro/features/scheduling/domain/services/protocol_cascade_service.dart';

/// Test-only fixture that seeds canonical scheduling scenarios
/// ("Friends Zone" and "Mounjaro Clinical Study") for unit/integration tests.
class DemoSeedService {
  static const String friendsZoneTypeId = 'type_friends_zone';
  static const String mounjaroStudyTypeId = 'type_mounjaro_study';

  static const String mendyEntityId = 'entity_mendy';
  static const String patient101EntityId = 'entity_patient_101';
  static const String patient102EntityId = 'entity_patient_102';

  static const String patient101EnrollmentId = 'enrollment_patient_101';
  static const String patient102EnrollmentId = 'enrollment_patient_102';

  static bool _inMemoryCleanSlateFlag = false;

  final SchedulingRepository _repository;

  const DemoSeedService(this._repository);

  Future<bool> isCleanSlateEnabled() async => _inMemoryCleanSlateFlag;

  Future<void> clearToCleanSlate() async {
    _inMemoryCleanSlateFlag = true;
    await _repository.clearAllData();
    await _repository.saveWorkSchedule(const WorkSchedule());
  }

  Future<bool> seedIfEmpty({DateTime? referenceDate}) async {
    if (await isCleanSlateEnabled()) {
      return false;
    }
    final existingTypes = await _repository.getAllEventTypes();
    if (existingTypes.isNotEmpty) {
      return false;
    }
    await resetAndSeed(referenceDate: referenceDate);
    return true;
  }

  Future<void> resetAndSeed({DateTime? referenceDate}) async {
    _inMemoryCleanSlateFlag = false;
    await _repository.clearAllData();

    final anchorMonday = _normalizeToMonday(
      referenceDate ?? DateTime(2026, 11, 9),
    );

    const workSchedule = WorkSchedule(
      workDays: {
        DateTime.monday,
        DateTime.tuesday,
        DateTime.wednesday,
        DateTime.thursday,
        DateTime.friday,
      },
      startHour: 8,
      startMinute: 0,
      endHour: 18,
      endMinute: 0,
    );
    await _repository.saveWorkSchedule(workSchedule);

    const friendsZoneType = EventType(
      id: friendsZoneTypeId,
      name: 'Friends Zone',
      colorHex: '#7C4DFF',
      workHoursConstraint: WorkHoursConstraint.outsideWorkHours,
      minDuration: Duration(minutes: 60),
      maxDuration: Duration(minutes: 90),
      bufferBefore: Duration.zero,
      bufferAfter: Duration.zero,
      schedulingMode: SchedulingMode.suggestTopRanked,
      allowedTimeWindows: [
        DayTimeWindow(
          dayOfWeek: DateTime.thursday,
          startHour: 19,
          endHour: 22,
        ),
        DayTimeWindow(
          dayOfWeek: DateTime.saturday,
          startHour: 12,
          endHour: 18,
        ),
      ],
    );

    const mounjaroStudyType = EventType(
      id: mounjaroStudyTypeId,
      name: 'Mounjaro Clinical Study',
      colorHex: '#00897B',
      workHoursConstraint: WorkHoursConstraint.workHoursOnly,
      minDuration: Duration(minutes: 45),
      maxDuration: Duration(minutes: 45),
      bufferBefore: Duration(minutes: 15),
      bufferAfter: Duration(minutes: 15),
      schedulingMode: SchedulingMode.instantAuto,
      allowedTimeWindows: [
        DayTimeWindow(
          dayOfWeek: DateTime.monday,
          startHour: 8,
          endHour: 12,
        ),
        DayTimeWindow(
          dayOfWeek: DateTime.wednesday,
          startHour: 8,
          endHour: 12,
        ),
      ],
    );

    await _repository.upsertEventType(friendsZoneType);
    await _repository.upsertEventType(mounjaroStudyType);

    const mendy = Entity(
      id: mendyEntityId,
      name: 'Mendy',
      phone: '+1 555-0199',
      email: 'mendy@example.com',
      defaultEventTypeId: friendsZoneTypeId,
    );

    const patient101 = Entity(
      id: patient101EntityId,
      name: 'Patient 101',
      phone: '+1 555-0101',
      email: 'patient101@clinical.example.org',
      defaultEventTypeId: mounjaroStudyTypeId,
    );

    const patient102 = Entity(
      id: patient102EntityId,
      name: 'Patient 102',
      phone: '+1 555-0102',
      email: 'patient102@clinical.example.org',
      defaultEventTypeId: mounjaroStudyTypeId,
      customAvailabilityOverrides: [
        DayTimeWindow(
          dayOfWeek: DateTime.wednesday,
          startHour: 10,
          endHour: 12,
        ),
      ],
    );

    await _repository.upsertEntity(mendy);
    await _repository.upsertEntity(patient101);
    await _repository.upsertEntity(patient102);

    final enrollment101 = ProtocolEnrollment(
      id: patient101EnrollmentId,
      entityId: patient101.id,
      eventTypeId: mounjaroStudyType.id,
      protocolName: 'Mounjaro Phase 3 — Cohort A',
      startDate: anchorMonday,
      totalVisits: 24,
      cadenceDays: 14,
      toleranceWindowDays: 3,
    );

    final enrollment102 = ProtocolEnrollment(
      id: patient102EnrollmentId,
      entityId: patient102.id,
      eventTypeId: mounjaroStudyType.id,
      protocolName: 'Mounjaro Phase 3 — Cohort B',
      startDate: anchorMonday,
      totalVisits: 24,
      cadenceDays: 14,
      toleranceWindowDays: 3,
    );

    await _repository.upsertProtocolEnrollment(enrollment101);
    await _repository.upsertProtocolEnrollment(enrollment102);

    final List<Appointment> allSeededAppointments = [];
    final List<TimeRange> cumulativeBusySlots = [];

    final visits101 = ProtocolCascadeService.generateInitialSequence(
      enrollment: enrollment101,
      eventType: mounjaroStudyType,
      workSchedule: workSchedule,
      entity: patient101,
      busySlots: cumulativeBusySlots,
    );
    allSeededAppointments.addAll(visits101);
    cumulativeBusySlots.addAll(visits101.map((a) => a.timeRange));

    final visits102 = ProtocolCascadeService.generateInitialSequence(
      enrollment: enrollment102,
      eventType: mounjaroStudyType,
      workSchedule: workSchedule,
      entity: patient102,
      busySlots: cumulativeBusySlots,
    );
    allSeededAppointments.addAll(visits102);
    cumulativeBusySlots.addAll(visits102.map((a) => a.timeRange));

    final mendySlot = TimeRange(
      start: DateTime(
        anchorMonday.year,
        anchorMonday.month,
        anchorMonday.day + 1,
        22,
        0,
      ),
      end: DateTime(
        anchorMonday.year,
        anchorMonday.month,
        anchorMonday.day + 1,
        23,
        0,
      ),
    );

    allSeededAppointments.add(
      Appointment(
        id: 'apt_mendy_hangout_1',
        entityId: mendy.id,
        eventTypeId: friendsZoneType.id,
        timeRange: mendySlot,
        status: AppointmentStatus.suggested,
      ),
    );

    await _repository.upsertAppointmentsBatch(allSeededAppointments);
  }

  static DateTime _normalizeToMonday(DateTime date) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final daysSinceMonday = (dayStart.weekday - DateTime.monday) % 7;
    if (daysSinceMonday == 0) return dayStart;
    return dayStart.subtract(Duration(days: daysSinceMonday));
  }
}
