import 'dart:io';

import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('home forwards known lake depth to the same model as details', (
    tester,
  ) async {
    final bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
    final now = DateTime(2026, 12, 1, 14);
    final model = bundle.modelFor('Esox lucius')!;
    final expected = model
        .assess(now, currentActivityFacts(now, latitude: 64.2, meanDepthM: 9.5))
        .index!
        .round();
    final missingDepth = model
        .assess(now, currentActivityFacts(now, latitude: 64.2))
        .index!
        .round();
    expect(expected, isNot(missingDepth));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hybridBundleProvider.overrideWith((ref) async => bundle),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: const [LocalFish('Esox lucius')],
                status: 'observed',
                at: now,
              ),
            ),
          ),
          activityClockProvider.overrideWith((ref) => Stream.value(now)),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: HomeActivityIndex(
              waterbodyId: 'depth',
              latitude: 64.2,
              meanDepthM: 9.5,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Activity $expected'), findsOneWidget);
  });
  testWidgets('basin species are labelled separately from local evidence', (
    tester,
  ) async {
    final bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          favoritesOwnerProvider.overrideWithValue(null),
          hybridBundleProvider.overrideWith((ref) async => bundle),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: const [LocalFish('Esox lucius')],
                basinSpecies: const [
                  LocalFish('Esox lucius'),
                  LocalFish('Rutilus rutilus'),
                ],
                basinName: 'Oulujoki',
                status: 'observed',
                at: DateTime(2026),
              ),
            ),
          ),
          activityClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 6)),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(waterbodyId: 'basin', latitude: 61),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Esox lucius'), findsOneWidget);
    expect(find.textContaining('Rutilus rutilus'), findsNothing);
    await tester.ensureVisible(find.text('River basin species · Oulujoki (1)'));
    await tester.tap(find.text('River basin species · Oulujoki (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Roach · Rutilus rutilus'), findsOneWidget);
    expect(find.text('Known in the basin'), findsOneWidget);
    expect(find.textContaining('Esox lucius'), findsOneWidget);
    expect(
      find.textContaining(
        'Presence in this particular waterbody is unconfirmed.',
      ),
      findsOneWidget,
    );
  });
  testWidgets(
    'unknown lake has no global fish and selected target is labelled',
    (tester) async {
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesOwnerProvider.overrideWithValue(null),
            hybridBundleProvider.overrideWith((ref) async => bundle),
            waterbodyFishProvider.overrideWith(
              (ref, id) => Stream.value(
                WaterbodyFishFacts(
                  species: const [],
                  status: 'unknown',
                  at: DateTime(2026),
                ),
              ),
            ),
            activityClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 6)),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: HybridForecastPanel(
                  waterbodyId: 'unknown',
                  latitude: 61,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Esox lucius'), findsNothing);
      expect(find.textContaining('Perca fluviatilis'), findsNothing);
      expect(find.textContaining('No confirmed species data'), findsOneWidget);
      await tester.tap(find.text('Choose species to calculate'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'Scardinius erythrophthalmus',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rudd'));
      await tester.pumpAndSettle();
      expect(find.text('Rudd · Scardinius erythrophthalmus'), findsOneWidget);
      expect(find.textContaining('Selected by you;'), findsOneWidget);
      expect(find.textContaining('Esox lucius'), findsNothing);
    },
  );
  testWidgets('real weights show index and real held-out errors', (
    tester,
  ) async {
    final bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          favoritesOwnerProvider.overrideWithValue(null),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: id == 'two'
                    ? const [LocalFish('Rutilus rutilus')]
                    : const [LocalFish('Esox lucius')],
                status: 'observed',
                at: DateTime(2026),
              ),
            ),
          ),
          hybridBundleProvider.overrideWith((ref) async => bundle),
          activityClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12)),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(
                waterbodyId: 'test-lake',
                latitude: 61,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Esox lucius'), findsOneWidget);
    expect(find.textContaining('Perca fluviatilis'), findsNothing);
    await tester.tap(find.textContaining('Esox lucius'));
    await tester.pumpAndSettle();
    expect(find.text('Checks on real fishing observations'), findsOneWidget);
    expect(find.textContaining('Future dates:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('a measured temperature does not follow a different lake', (
    tester,
  ) async {
    final bundle = HybridBundle(
      File('assets/models/hybrid_activity.json').readAsStringSync(),
    );
    var waterbody = 'one';
    late StateSetter change;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          favoritesOwnerProvider.overrideWithValue(null),
          waterbodyFishProvider.overrideWith(
            (ref, id) => Stream.value(
              WaterbodyFishFacts(
                species: id == 'two'
                    ? const [LocalFish('Rutilus rutilus')]
                    : const [LocalFish('Esox lucius')],
                status: 'observed',
                at: DateTime(2026),
              ),
            ),
          ),
          hybridBundleProvider.overrideWith((ref) async => bundle),
          activityClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12)),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) {
                  change = setState;
                  return HybridForecastPanel(
                    waterbodyId: waterbody,
                    latitude: 61,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('activity-water-temperature-one')),
      '17',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    change(() => waterbody = 'two');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('activity-water-temperature-one')),
      findsNothing,
    );
    expect(find.textContaining('Esox lucius'), findsNothing);
    expect(find.textContaining('Rutilus rutilus'), findsOneWidget);
    final input = tester.widget<EditableText>(find.byType(EditableText));
    expect(input.controller.text, isEmpty);
  });
}
