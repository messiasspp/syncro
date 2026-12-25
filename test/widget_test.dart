import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncro/features/scheduling/data/calendar/calendar_client.dart';
import 'package:syncro/features/scheduling/data/repositories/scheduling_repository.dart';
import 'package:syncro/features/scheduling/presentation/providers/scheduling_providers.dart';
import 'package:syncro/main.dart';

void main() {
  testWidgets(
      'SyncroApp renders 5-tab UI cleanly with empty state and toggles EN/PT-BR localization in Settings',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          schedulingRepositoryProvider
              .overrideWithValue(InMemorySchedulingRepository()),
          calendarClientProvider.overrideWithValue(InMemoryCalendarClient()),
        ],
        child: const SyncroApp(),
      ),
    );

    await tester.pumpAndSettle();

    // 1. Verify AppBar ('Syncro') & 5 Navigation Destinations in English
    expect(find.text('Syncro'), findsOneWidget);
    expect(find.text('Agenda'), findsWidgets);
    expect(find.text('Groups'), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    expect(find.text('Scheduler'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);

    // 2. Verify Agenda Tab starts clean with zero mockup appointments
    expect(find.text('No appointments found for this filter.'), findsOneWidget);
    expect(find.text('Friends Zone'), findsNothing);

    // 3. Navigate to Groups tab
    await tester.tap(find.text('Groups'));
    await tester.pumpAndSettle();
    expect(
      find.text('Groups & Scheduling Rules'),
      findsOneWidget,
    );
    expect(find.text('No groups yet'), findsOneWidget);

    // 4. Navigate to People tab
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(
      find.text('People, Friends & Patients'),
      findsOneWidget,
    );
    expect(find.text('No people yet'), findsOneWidget);

    // 5. Navigate to Scheduler tab
    await tester.tap(find.text('Scheduler'));
    await tester.pumpAndSettle();
    expect(find.text('Smart Slot Finder'), findsOneWidget);
    expect(find.text('Protocol Cascade'), findsOneWidget);

    // 6. Navigate to Settings tab & toggle EN -> PT-BR inside Settings
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Language & Time Format'), findsOneWidget);

    await tester.tap(find.text('Português (Brasil)'));
    await tester.pumpAndSettle();
    expect(find.text('Syncro'), findsOneWidget);
    expect(find.text('Idioma e Formato de Hora'), findsOneWidget);
  });
}
