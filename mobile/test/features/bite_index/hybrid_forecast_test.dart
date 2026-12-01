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
    expect(find.text('$expected%'), findsOneWidget);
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
    expect(
      find.byKey(const ValueKey('activity-fish-Esox lucius')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('activity-fish-Rutilus rutilus')),
      findsNothing,
    );
    await tester.ensureVisible(find.text('River basin species · Oulujoki (1)'));
    await tester.tap(find.text('River basin species · Oulujoki (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Roach'), findsOneWidget);
    expect(find.text('Known in the basin'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('activity-fish-Esox lucius')),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Presence in this particular waterbody is unconfirmed.',
      ),
      findsNothing,
    );
  });
  testWidgets('forecast hides manual controls and calculation diagnostics', (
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
                status: 'observed',
                at: DateTime(2026),
              ),
            ),
          ),
          activityClockProvider.overrideWith(
            (ref) => Stream.value(DateTime(2026, 12)),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(waterbodyId: 'lake', latitude: 61),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Saved forecasts and fishing results remain private on this device.',
      ),
      findsNothing,
    );
    await tester.tap(find.byTooltip('Data privacy'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Saved forecasts and fishing results remain private on this device.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Choose species to calculate'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('activity-fish-Esox lucius')));
    await tester.pumpAndSettle();
    expect(find.text('Checks on real fishing observations'), findsNothing);
    expect(find.textContaining('Future dates:'), findsNothing);
    expect(find.textContaining('Known inputs'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('unknown species data stays quiet without inventing fish', (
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
                species: const [],
                status: 'unknown',
                at: DateTime(2026),
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(waterbodyId: 'unknown'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No confirmed species data'), findsNothing);
    expect(
      find.byKey(const ValueKey('activity-fish-Esox lucius')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('activity-fish-Perca fluviatilis')),
      findsNothing,
    );
  });
}
