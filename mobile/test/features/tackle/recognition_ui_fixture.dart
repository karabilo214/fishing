import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/display_units_provider.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/data/media_vault.dart';
import 'package:fishtactix/features/tackle/data/tackle_recognition_repository.dart';
import 'package:fishtactix/features/tackle/presentation/tackle_screen.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'recognition_fixture.dart';

Future<ProviderContainer> mountRecognitionUi(
  WidgetTester tester,
  RecognitionFixture fixture,
) async {
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(fixture.db),
      mediaVaultProvider.overrideWithValue(fixture.vault),
      mediaRepositoryProvider.overrideWithValue(fixture.media),
      mediaOwnerContextProvider.overrideWithValue(fixture.access),
      tackleRecognitionRepositoryProvider.overrideWithValue(
        fixture.recognition,
      ),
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
        home: TackleScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> runRecognitionUi(
  WidgetTester tester,
  RecognitionFixture fixture,
) async {
  await tester.tap(find.text('Recognize from photo'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('recognition-choose-photo')));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(CheckboxListTile).first);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text('Confirm'),
    300,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Confirm'));
  await tester.pumpAndSettle();
  expect(fixture.postedKeys, isEmpty);
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('recognition-start')),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('recognition-start')));
  await tester.pumpAndSettle();
  expect(
    find.textContaining('Visible content and text remain'),
    findsOneWidget,
  );
  expect(fixture.postedKeys, isEmpty);
  await tester.tap(find.byKey(const ValueKey('recognition-consent')));
  await tester.pumpAndSettle();
  expect(fixture.postedKeys, hasLength(1));
  if (find.text('Check saved operation').evaluate().isNotEmpty) {
    await tester.tap(find.text('Check saved operation'));
    await tester.pumpAndSettle();
  }
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey('recognition-list')),
        matching: find.byType(Scrollable),
      )
      .first;
  for (final field in ['category', 'name']) {
    final finder = find.byKey(ValueKey('recognition-field-$field'));
    await tester.scrollUntilVisible(finder, 300, scrollable: scrollable);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }
  final apply = find.byKey(const ValueKey('recognition-apply'));
  await tester.scrollUntilVisible(apply, 400, scrollable: scrollable);
  expect(await fixture.db.select(fixture.db.tackleItems).get(), isEmpty);
  await tester.tap(apply);
  await tester.pumpAndSettle();
  expect(
    tester
        .widget<TextField>(find.byKey(const ValueKey('tackle-name')))
        .controller!
        .text,
    'Proposed lure',
  );
  expect(await fixture.db.select(fixture.db.tackleItems).get(), isEmpty);
  await tester.scrollUntilVisible(
    find.text('Save'),
    400,
    scrollable: find
        .descendant(
          of: find.byKey(const ValueKey('tackle-form-list')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.tap(find.text('Save'));
  await tester.pumpAndSettle();
  expect(
    (await fixture.db.select(fixture.db.tackleItems).get()).single.payload,
    contains('Proposed lure'),
  );
  expect(fixture.postedKeys, hasLength(1));
  expect(fixture.gets, 1);
}
