import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/fish_recognition/data/fish_recognition_repository.dart';
import 'package:fishtactix/features/fish_recognition/presentation/fish_recognition_screen.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/wait_for_widget.dart';
import 'recognition_fixture.dart';

Future<ProviderContainer> mountFish(
  WidgetTester tester,
  RecognitionFixture fixture, {
  bool guest = false,
}) async {
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(fixture.db),
      mediaVaultProvider.overrideWithValue(fixture.vault),
      mediaRepositoryProvider.overrideWithValue(fixture.media),
      mediaOwnerContextProvider.overrideWithValue(
        guest
            ? const MediaOwnerContext(
                ownerId: 'guest',
                cloudAllowed: false,
                sessionEpoch: 1,
              )
            : fixture.access,
      ),
      fishRecognitionRepositoryProvider.overrideWithValue(fixture.recognition),
      displayUnitsProvider.overrideWithValue(const AsyncData(DisplayUnits())),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: FishRecognitionScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await waitForWidget(tester, find.byType(Scrollable));
  return container;
}

Future<void> readyFish(WidgetTester tester, RecognitionFixture fixture) async {
  await tester.tap(find.text('Choose one photo'));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(CheckboxListTile).first);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('Confirm'),
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.ensureVisible(find.widgetWithText(FilledButton, 'Confirm'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Confirm'));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('fish-recognition-start')),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byKey(const ValueKey('fish-recognition-start')));
  await tester.pumpAndSettle();
  expect(fixture.postedKeys, isEmpty);
  expect(find.textContaining('reference description and size'), findsOneWidget);
  await tester.tap(find.text('Confirm'));
  await tester.pumpAndSettle();
  expect(fixture.postedKeys, hasLength(1));
  await tester.scrollUntilVisible(
    find.text('Check saved operation'),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.text('Check saved operation'));
  await tester.pumpAndSettle();
}

void main() {
  late RecognitionFixture fixture;
  setUp(() async {
    fixture = RecognitionFixture();
    await fixture.prepare();
  });
  tearDown(() async => await fixture.close());
  testWidgets('guest gate keeps catalogue manual access without calls', (
    tester,
  ) async {
    final c = await mountFish(tester, fixture, guest: true);
    expect(find.textContaining('verify your account'), findsNothing);
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(find.textContaining('verify your account'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(fixture.postedKeys, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    c.dispose();
    await tester.pumpAndSettle();
  });
  testWidgets(
    'explicit analysis confirms local measurements without catch CRUD',
    (tester) async {
      final c = await mountFish(tester, fixture);
      await readyFish(tester, fixture);
      await tester.scrollUntilVisible(
        find.text('Esox lucius').first,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Esox lucius').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Esox lucius').first);
      await tester.pumpAndSettle();
      final actual = find.widgetWithText(
        TextField,
        'Actually measured length (optional) (m)',
      );
      await tester.scrollUntilVisible(
        actual,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(actual, '0.31');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('fish-recognition-confirm')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('fish-recognition-confirm')),
      );
      await tester.pumpAndSettle();
      await waitForWidget(
        tester,
        find.byKey(const ValueKey('fish-recognition-confirm')).hitTestable(),
      );
      await tester.tap(find.byKey(const ValueKey('fish-recognition-confirm')));
      await tester.pumpAndSettle();
      await waitForWidget(tester, find.text('Review confirmed locally'));
      expect(find.text('Review confirmed locally'), findsOneWidget);
      final rows = await tester.runAsync(
        () => fixture.db.select(fixture.db.fishRecognitionReviews).get(),
      );
      expect(rows, hasLength(1));
      expect(rows!.single.payload, contains('0.31'));
      expect(fixture.postedKeys, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      c.dispose();
      await tester.pumpAndSettle();
      final reopened = await mountFish(tester, fixture);
      await tester.ensureVisible(find.text('Saved result'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved result'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.widgetWithText(
          TextField,
          'Actually measured length (optional) (m)',
        ),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(
              find.widgetWithText(
                TextField,
                'Actually measured length (optional) (m)',
              ),
            )
            .controller!
            .text,
        '0.31',
      );
      expect(fixture.postedKeys, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      reopened.dispose();
      await tester.pumpAndSettle();
    },
  );
  testWidgets('source deletion disables confirmation without saving a review', (
    tester,
  ) async {
    final c = await mountFish(tester, fixture);
    await readyFish(tester, fixture);
    await tester.ensureVisible(find.text('Esox lucius').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Esox lucius').first);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => fixture.media.applyRemoteMetadata(
        recognitionOwner,
        fixture.mediaId,
        '2',
        null,
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('fish-recognition-confirm'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    final reviews = await tester.runAsync(
      () => fixture.db.select(fixture.db.fishRecognitionReviews).get(),
    );
    expect(reviews, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pumpAndSettle();
  });
  testWidgets('narrow screen with large text remains scrollable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = await mountFish(tester, fixture);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const FishRecognitionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await waitForWidget(tester, find.byType(Scrollable));
    final button = find.byKey(const ValueKey('fish-recognition-start'));
    for (
      var attempt = 0;
      attempt < 50 && button.evaluate().isEmpty;
      attempt++
    ) {
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(
        (position.pixels + 200).clamp(0, position.maxScrollExtent),
      );
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(button);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
    await tester.pumpAndSettle();
  });
}
