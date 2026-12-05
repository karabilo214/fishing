import 'dart:async';

import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_control.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'relief_fixtures.dart';
import 'relief_survey_fixtures.dart';

void main() {
  late ReliefMapView view;
  final drawn = <ReliefMapView?>[];
  setUp(() {
    drawn.clear();
    view = ReliefMapView.fromSnapshots(body, dataset, [
      snapshot(reliefResponse(body, dataset)),
    ]);
  });
  Widget app({
    Map<String, String> sources = const {dataset: 'Measured source'},
    String locale = 'en',
    double scale = 1,
    bool fail = false,
    int epoch = 0,
    String bodyId = body,
    Stream<ReliefMapView>? stream,
    ReliefMapView? profile,
  }) => ProviderScope(
    overrides: [
      reliefMapViewProvider(('another-body', dataset)).overrideWith(
        (ref) => Stream.value(ReliefMapView.empty('another-body', dataset)),
      ),
      reliefMapViewProvider((body, dataset))
          .overrideWith((ref) => stream ?? Stream.value(view)),
      reliefMapViewProvider(
        (body, 'other'),
      ).overrideWith((ref) => Stream.value(ReliefMapView.empty(body, 'other'))),
    ],
    child: MaterialApp(
      theme: AppTheme.dark(),
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              child: ReliefMapControl(
                body: bodyId,
                styleEpoch: epoch,
                sources: sources,
                profile: profile,
                onChanged: (data) async {
                  if (fail && data != null) {
                    throw StateError('Style unavailable');
                  }
                  drawn.add(data);
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'shows reviewed geometry from the cached card without profile labels',
    (tester) async {
      final profile = ReliefMapView.fromProfile(body, {
        'revision': 'a' * 64,
        'features': [
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [27, 62],
            },
            'properties': {'kind': 'slope_break_candidate'},
          },
        ],
      })!;
      await tester.pumpWidget(
        app(
          sources: const {ReliefMapView.profileDataset: 'Measured depths'},
          profile: profile,
        ),
      );
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      expect(drawn.last, profile);
      expect(find.text('Possible depressions'), findsNothing);
      expect(find.text('©swisstopo'), findsNothing);
    },
  );

  testWidgets('toggles saved contours on and off in one tap', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(drawn.last, isNull);
    await tester.tap(find.byType(FilterChip));
    await tester.pumpAndSettle();
    expect(drawn.last, view);
    expect(find.text('Possible depressions'), findsOneWidget);
    expect(find.text('Possible rises'), findsOneWidget);
    expect(
      tester.getSize(find.byType(FilterChip)).height,
      greaterThanOrEqualTo(56),
    );
    await tester.tap(find.byType(FilterChip));
    await tester.pumpAndSettle();
    expect(drawn.last, isNull);
  });
  testWidgets(
    'multiple sources require a choice and never render two datasets together',
    (tester) async {
      await tester.pumpWidget(
        app(
          sources: const {dataset: 'Measured source', 'other': 'Other source'},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      expect(find.text('Measured source'), findsOneWidget);
      expect(drawn.whereType<ReliefMapView>(), isEmpty);
      await tester.tap(find.text('Measured source'));
      await tester.pumpAndSettle();
      expect(drawn.last!.dataset, dataset);
      await tester.tap(find.byTooltip('Relief data'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other source'));
      await tester.pumpAndSettle();
      expect(drawn.last!.dataset, 'other');
      expect(drawn.last!.hasFeatures, false);
    },
  );
  testWidgets(
    'incomplete coverage is visible and revocation removes geometry',
    (tester) async {
      final controller = StreamController<ReliefMapView>();
      addTearDown(controller.close);
      final a = survey('S1');
      view = ReliefMapView.fromSnapshots(body, dataset, [
        snapshot(root([a, survey('S2')])),
        snapshot(part(a)),
      ]);
      await tester.pumpWidget(app(stream: controller.stream));
      controller.add(view);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      expect(find.text('Incomplete coverage'), findsOneWidget);
      controller.add(ReliefMapView.empty(body, dataset));
      await tester.pumpAndSettle();
      expect(drawn.last!.hasFeatures, false);
      expect(find.text('No data'), findsOneWidget);
    },
  );
  testWidgets(
    'a native rendering failure is visible without breaking the map control',
    (tester) async {
      await tester.pumpWidget(app(fail: true));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      expect(find.text('Could not display relief'), findsOneWidget);
    },
  );
  testWidgets('a SQLite validation error clears the last rendered contours', (
    tester,
  ) async {
    final controller = StreamController<ReliefMapView>();
    addTearDown(controller.close);
    await tester.pumpWidget(app(stream: controller.stream));
    controller.add(view);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilterChip));
    await tester.pumpAndSettle();
    expect(drawn.last, view);
    controller.addError(
      const FormatException('Stored relief integrity check failed'),
    );
    await tester.pumpAndSettle();
    expect(drawn.last, isNull);
    expect(find.text('No data'), findsOneWidget);
  });
  testWidgets(
    'changing waterbody resets the toggle and never reuses the old view',
    (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      await tester.pumpWidget(app(bodyId: 'another-body'));
      await tester.pumpAndSettle();
      expect(drawn.last, isNull);
      expect(
        tester.widget<FilterChip>(find.byType(FilterChip)).selected,
        false,
      );
    },
  );
  testWidgets('style reload requests the saved overlay again', (tester) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilterChip));
    await tester.pumpAndSettle();
    final count = drawn.length;
    await tester.pumpWidget(app(epoch: 1));
    await tester.pumpAndSettle();
    expect(drawn.length, greaterThan(count));
    expect(drawn.last, view);
  });
  testWidgets(
    'details show survey date attribution and navigation restriction',
    (tester) async {
      final data = reliefResponse(body, dataset);
      (data['artifact']! as Map<String, Object?>)['data_date'] = '2016-09-13';
      view = ReliefMapView.fromSnapshots(body, dataset, [snapshot(data)]);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Relief data'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2016'), findsOneWidget);
      expect(find.text('Synthetic'), findsOneWidget);
      expect(find.text('Not for navigation'), findsOneWidget);
    },
  );

  for (final locale in ['en', 'ru', 'uk', 'de']) {
    testWidgets('$locale control remains usable with large text', (
      tester,
    ) async {
      await tester.pumpWidget(app(locale: locale, scale: 2));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(FilterChip));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
