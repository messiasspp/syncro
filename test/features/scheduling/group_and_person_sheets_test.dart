import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncro/core/services/device_contact_service.dart';
import 'package:syncro/core/theme/syncro_theme.dart';
import 'package:syncro/features/scheduling/data/calendar/calendar_client.dart';
import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/domain/models/entity.dart';
import 'package:syncro/features/scheduling/domain/models/event_type.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/features/scheduling/presentation/screens/scheduler_screen.dart';
import 'package:syncro/features/scheduling/presentation/widgets/group_form_sheet.dart';
import 'package:syncro/features/scheduling/presentation/widgets/person_form_sheet.dart';
import 'package:syncro/features/scheduling/presentation/widgets/quick_create_event_sheet.dart';

void main() {
  testWidgets(
    'GroupFormSheet creates EventType with auto-generated code and inline time window without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final calendarClient = InMemoryCalendarClient();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(calendarClient),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => GroupFormSheet.show(ctx),
                  child: const Text('Open Group Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Group Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('New Group'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Group Name'),
        'Cardiology Trial',
      );
      await tester.pumpAndSettle();

      // Auto-generated code updates live preview badge and code field
      expect(find.text('CT - Patient 101'), findsOneWidget);

      // Expand inline DayTimeWindowEditor and add Afternoon shift on Monday
      await tester.ensureVisible(find.text('Add Time Window'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Time Window'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Afternoon (13–17)'));
      await tester.tap(find.text('Afternoon (13–17)'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Add Window'));
      await tester.tap(find.text('Add Window'));
      await tester.pumpAndSettle();

      expect(find.text('Mon 13:00–17:00'), findsOneWidget);

      // Save Group
      await tester.tap(find.text('Save Group'));
      await tester.pumpAndSettle();

      final groups = await repo.getAllEventTypes();
      expect(groups.length, equals(1));
      expect(groups.first.name, equals('Cardiology Trial'));
      expect(groups.first.code, equals('CT'));
      expect(
        groups.first.allowedTimeWindows,
        contains(
          const DayTimeWindow(
            dayOfWeek: DateTime.monday,
            startHour: 13,
            endHour: 17,
          ),
        ),
      );
    },
  );

  testWidgets(
    'PersonFormSheet creates and edits Entity with live initials, group pill, and contact channels',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final calendarClient = InMemoryCalendarClient();
      const group = EventType(
        id: 'et_trial',
        name: 'Cardiology Trial',
        code: 'CT',
        colorHex: '#14B8A6',
        minDuration: Duration(minutes: 45),
        maxDuration: Duration(minutes: 60),
      );
      await repo.upsertEventType(group);

      Entity? editingTarget;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(calendarClient),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => PersonFormSheet.show(
                    ctx,
                    existing: editingTarget,
                    initialEventTypes: const [group],
                  ),
                  child: const Text('Open Person Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      // Create new person
      await tester.tap(find.text('Open Person Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('New Person'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Ana Silva',
      );
      await tester.pumpAndSettle();
      expect(find.text('AS'), findsOneWidget);

      await tester.tap(find.text('CT • Cardiology Trial').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'WhatsApp / Phone'),
        '+55 11 98888-7777',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Email'),
        'ana@example.com',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      final savedList = await repo.getAllEntities();
      expect(savedList.length, equals(1));
      final saved = savedList.first;
      expect(saved.name, equals('Ana Silva'));
      expect(saved.defaultEventTypeId, equals('et_trial'));
      expect(saved.phone, equals('+55 11 98888-7777'));
      expect(saved.email, equals('ana@example.com'));

      // Edit the same person
      editingTarget = saved;
      await tester.tap(find.text('Open Person Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Edit Person'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Ana Souza',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      final updated = await repo.getEntityById(saved.id);
      expect(updated?.name, equals('Ana Souza'));
      expect(updated?.phone, equals('+55 11 98888-7777'));
    },
  );

  testWidgets(
    'PersonFormSheet imports Name, Phone, and Email from Select Existing Contact',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final calendarClient = InMemoryCalendarClient();
      const group = EventType(
        id: 'et_trial',
        name: 'Cardiology Trial',
        code: 'CT',
        colorHex: '#14B8A6',
        minDuration: Duration(minutes: 45),
        maxDuration: Duration(minutes: 60),
      );
      await repo.upsertEventType(group);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(calendarClient),
            deviceContactServiceProvider.overrideWithValue(
              const _FakeDeviceContactService(),
            ),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => PersonFormSheet.show(
                    ctx,
                    initialEventTypes: const [group],
                  ),
                  child: const Text('Open Person Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Person Sheet'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select Existing Contact'));
      await tester.pumpAndSettle();

      expect(find.text('CM'), findsOneWidget);
      expect(find.text('Carlos Mendes'), findsOneWidget);
      expect(find.text('+55 11 97777-6666'), findsOneWidget);
      expect(find.text('carlos@clinic.org'), findsOneWidget);

      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      final saved = await repo.getAllEntities();
      expect(saved.length, equals(1));
      expect(saved.first.name, equals('Carlos Mendes'));
      expect(saved.first.phone, equals('+55 11 97777-6666'));
      expect(saved.first.email, equals('carlos@clinic.org'));
    },
  );

  testWidgets(
    'PersonFormSheet allows creating a new Group inline and auto-selects it for the new Person',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final calendarClient = InMemoryCalendarClient();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(calendarClient),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => PersonFormSheet.show(
                    ctx,
                    initialEventTypes: const [],
                  ),
                  child: const Text('Open Person Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Person Sheet'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Lucas Rocha',
      );
      await tester.pumpAndSettle();
      expect(find.text('LR'), findsOneWidget);

      await tester.ensureVisible(find.text('+ Create Group'));
      await tester.tap(find.text('+ Create Group'));
      await tester.pumpAndSettle();

      expect(find.text('Save Group'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Group Name'),
        'Neurology Study',
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Group'));
      await tester.pumpAndSettle();

      // Returned to PersonFormSheet with entered name preserved & new group selected
      expect(find.text('NS • Neurology Study'), findsWidgets);
      expect(find.text('LR'), findsOneWidget);

      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      final groups = await repo.getAllEventTypes();
      final neuro = groups.where((g) => g.name == 'Neurology Study').toList();
      expect(neuro.length, equals(1));
      expect(neuro.first.code, equals('NS'));

      final entities = await repo.getAllEntities();
      final lucas = entities.where((e) => e.name == 'Lucas Rocha').toList();
      expect(lucas.length, equals(1));
      expect(lucas.first.defaultEventTypeId, equals(neuro.first.id));
    },
  );

  testWidgets(
    'SchedulerScreen lets user add People inline from empty state and when populated',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final calendarClient = InMemoryCalendarClient(initialCalendars: const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(calendarClient),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: const Scaffold(body: SchedulerScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Empty state shows inline New Person button
      expect(find.text('New Person'), findsOneWidget);
      await tester.ensureVisible(find.text('New Person'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Person'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Ana Silva',
      );
      await tester.ensureVisible(find.text('Save Person'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      // Auto-selected in Scheduler dropdown without leaving SchedulerScreen
      expect(find.byType(SchedulerScreen), findsOneWidget);
      expect(find.text('Ana Silva'), findsOneWidget);

      // Add a second person via the inline tonal button next to dropdown
      await tester.ensureVisible(find.byIcon(Icons.person_add_alt_1_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.person_add_alt_1_rounded));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Bruno Costa',
      );
      await tester.ensureVisible(find.text('Save Person'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      final entities = await repo.getAllEntities();
      expect(entities.map((e) => e.name), containsAll(['Ana Silva', 'Bruno Costa']));
      // Second person auto-selected; first appears as a FilterChip + inline ActionChip
      expect(find.text('Bruno Costa'), findsOneWidget);
      expect(find.text('Ana Silva'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'New Person'), findsOneWidget);
    },
  );

  testWidgets(
    'QuickCreateEventSheet lets user add Group and Person inline',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = InMemorySchedulingRepository();
      final calendarClient = InMemoryCalendarClient(initialCalendars: const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            schedulingRepositoryProvider.overrideWithValue(repo),
            calendarClientProvider.overrideWithValue(calendarClient),
          ],
          child: MaterialApp(
            theme: SyncroTheme.darkTheme,
            home: Scaffold(
              body: Builder(
                builder: (ctx) => ElevatedButton(
                  onPressed: () => QuickCreateEventSheet.show(
                    ctx,
                    onOpenSmartScheduler: () {},
                  ),
                  child: const Text('Open Quick Create'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Quick Create'));
      await tester.pumpAndSettle();

      // Empty state offers inline New Group & New Person
      await tester.ensureVisible(find.text('New Group'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Group'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Group Name'),
        'Therapy',
      );
      await tester.ensureVisible(find.text('Save Group'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Group'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('New Person'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('New Person'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Full Name'),
        'Julia Lima',
      );
      await tester.ensureVisible(find.text('Save Person'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Person'));
      await tester.pumpAndSettle();

      expect(find.text('THE • Therapy'), findsWidgets);
      expect(find.text('Julia Lima'), findsWidgets);
      expect(find.byIcon(Icons.person_add_alt_1_rounded), findsOneWidget);
    },
  );
}

class _FakeDeviceContactService extends DeviceContactService {
  const _FakeDeviceContactService();

  @override
  Future<PickedContact?> pickContact() async {
    return const PickedContact(
      name: 'Carlos Mendes',
      phone: '+55 11 97777-6666',
      email: 'carlos@clinic.org',
    );
  }
}
