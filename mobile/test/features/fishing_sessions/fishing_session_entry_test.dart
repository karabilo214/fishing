import 'package:fishtactix/core/session/guest_data.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_session_entry.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fishing_session_screen_test.dart'
    show FishingFixture, fixtureAccessProvider, mountFishing, unmountFishing;

void main() => fishingSessionEntryTests();

void fishingSessionEntryTests() {
  testWidgets('home entry stays hidden without an active fishing session', (
    tester,
  ) async {
    final fixture = FishingFixture();
    await fixture.prepare();
    final container = await mountFishing(
      tester,
      fixture,
      child: const Scaffold(body: FishingSessionEntry(allowStart: false)),
    );
    expect(find.byKey(const ValueKey('fishing-entry')), findsNothing);
    await unmountFishing(tester, container);
    await fixture.close();
  });
  testWidgets(
    'entry does not offer a new start while active session is loading',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fishingOwnerProvider.overrideWithValue(guestUserId),
            activeFishingSessionProvider.overrideWith(
              (ref, owner) => const Stream<FishingSession?>.empty(),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: FishingSessionEntry()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fishing-entry')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('entry fills its width and changes to paired active actions', (
    tester,
  ) async {
    final fixture = FishingFixture();
    await fixture.prepare();
    addTearDown(fixture.close);
    final container = await mountFishing(
      tester,
      fixture,
      child: const Scaffold(
        body: Center(child: SizedBox(width: 320, child: FishingSessionEntry())),
      ),
    );
    expect(find.text('Start fishing'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('fishing-entry'))).width,
      320,
    );
    await tester.runAsync(
      () => fixture.repository.startOrResume(
        guestUserId,
        FishingStartInput(placeName: 'Entry shore'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Start fishing'), findsNothing);
    expect(find.text('Go to fishing'), findsOneWidget);
    expect(find.text('Finish fishing'), findsOneWidget);
    final resume = tester.getRect(find.byKey(const ValueKey('fishing-entry')));
    final finish = tester.getRect(
      find.byKey(const ValueKey('fishing-entry-finish')),
    );
    expect(resume.top, finish.top);
    expect(resume.width, finish.width);
    await tester.tap(find.byKey(const ValueKey('fishing-entry-finish')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finish locally'));
    await tester.pumpAndSettle();
    expect(find.text('Start fishing'), findsOneWidget);
    final rows = await tester.runAsync(
      () => fixture.repository.watchAll(guestUserId).first,
    );
    expect(rows, hasLength(1));
    expect(rows!.single.endedAt, isNotNull);
    await unmountFishing(tester, container);
  });
  testWidgets(
    'same-owner epoch change during finish confirmation keeps session active',
    (tester) async {
      final fixture = FishingFixture();
      await fixture.prepare();
      addTearDown(fixture.close);
      await tester.runAsync(
        () => fixture.repository.startOrResume(
          guestUserId,
          FishingStartInput(placeName: 'Private shore'),
        ),
      );
      final container = await mountFishing(
        tester,
        fixture,
        child: const Scaffold(body: FishingSessionEntry()),
      );
      await tester.tap(find.byKey(const ValueKey('fishing-entry-finish')));
      await tester.pumpAndSettle();
      fixture.epoch++;
      container.read(fixtureAccessProvider.notifier).reenter();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish locally'));
      await tester.pumpAndSettle();
      final rows = await tester.runAsync(
        () => fixture.repository.watchAll(guestUserId).first,
      );
      expect(rows!.single.endedAt, isNull);
      expect(
        find.byKey(const ValueKey('fishing-entry-finish')),
        findsOneWidget,
      );
      await unmountFishing(tester, container);
    },
  );
}
