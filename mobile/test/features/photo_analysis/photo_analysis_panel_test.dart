import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_place_photo.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/photo_analysis/data/photo_analysis_repository.dart';
import 'package:fishtactix/features/photo_analysis/presentation/photo_analysis_panel.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'photo_analysis_fixture.dart';

void main() => photoAnalysisPanelTests();

void photoAnalysisPanelTests() {
  late PhotoAnalysisFixture f;
  setUp(() async {
    f = PhotoAnalysisFixture();
    await f.prepare();
  });
  tearDown(() async => await f.close());
  testWidgets('guest gate never constructs cloud analysis dependencies', (
    tester,
  ) async {
    var constructed = false;
    final guestPhoto = FishingPlacePhoto.fromJson({
      ...f.photo.toJson(),
      'owner_id': 'guest',
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mediaOwnerContextProvider.overrideWithValue(
            const MediaOwnerContext(
              ownerId: 'guest',
              cloudAllowed: false,
              sessionEpoch: 1,
            ),
          ),
          photoAnalysisRepositoryProvider.overrideWith((ref) {
            constructed = true;
            throw StateError('Guest constructed cloud analysis.');
          }),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PhotoAnalysisPanel(photo: guestPhoto)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(constructed, isFalse);
    expect(
      find.textContaining('Sign in and verify your account'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(f.db),
          mediaOwnerContextProvider.overrideWith((ref) => f.access),
          mediaRepositoryProvider.overrideWithValue(f.media),
          photoAnalysisRepositoryProvider.overrideWithValue(f.analysis),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PhotoAnalysisPanel(photo: f.photo),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'opening photo does not POST; analysis needs separate cost consent',
    (tester) async {
      await show(tester);
      expect(f.postedKeys, isEmpty);
      await tester.tap(find.byKey(const ValueKey('fishing-place-analyze')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(f.postedKeys, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();
      expect(f.postedKeys, hasLength(1));
      expect(
        find.text('Analysis is pending. Checking its progress is free.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('saved observations and assumptions read offline '
      'without another paid request', (tester) async {
    final id = (await tester.runAsync(() async {
      final request = (await f.analysis.start(f.photo, 'en'))!;
      await f.analysis.poll(photoOwner, request);
      return request;
    }))!;
    await show(tester);
    expect(find.text('Visible observations'), findsOneWidget);
    expect(find.text('AI assumptions'), findsOneWidget);
    expect(find.text('A1, B1'), findsOneWidget);
    expect(find.textContaining('Reeds are visible.'), findsOneWidget);
    expect(find.textContaining('not coordinates'), findsOneWidget);
    expect(f.postedKeys, [id]);
    expect(f.gets, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(f.gets, 1);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets('narrow layout and large text preserve analysis controls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(f.db),
          mediaOwnerContextProvider.overrideWith((ref) => f.access),
          mediaRepositoryProvider.overrideWithValue(f.media),
          photoAnalysisRepositoryProvider.overrideWithValue(f.analysis),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: PhotoAnalysisPanel(photo: f.photo),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('fishing-place-analyze')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'unverified local account shows a visible gate without paid requests',
    (tester) async {
      await tester.runAsync(
        () => f.db
            .into(f.db.syncState)
            .insertOnConflictUpdate(
              SyncStateCompanion.insert(
                key: 'account',
                value: jsonEncode({'id': photoOwner, 'email_verified': false}),
              ),
            ),
      );
      await show(tester);
      expect(
        find.textContaining('Sign in and verify your account'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('fishing-place-analyze')), findsNothing);
      expect(f.postedKeys, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
}
