import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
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
  testWidgets(
    'signed-in user saves a basin-only forecast from saved forecasts',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.runAsync(() => db.customSelect('SELECT 1').get());
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            favoritesOwnerProvider.overrideWithValue('signed-in-account'),
            hybridBundleProvider.overrideWith((ref) async => bundle),
            waterbodyFishProvider.overrideWith(
              (ref, id) => Stream.value(
                WaterbodyFishFacts(
                  species: const [],
                  basinSpecies: const [LocalFish('Esox lucius')],
                  basinName: 'Oulujoki',
                  status: 'unknown',
                  at: DateTime(2026),
                ),
              ),
            ),
            activityClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 6, 1, 12)),
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: HybridForecastPanel(
                  waterbodyId: 'river',
                  latitude: 64.2,
                  longitude: 27.72,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('My saved forecasts'));
      await tester.tap(find.text('My saved forecasts'));
      await tester.pumpAndSettle();
      final save = find.byKey(const ValueKey('save-current-forecast'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final rows = (await tester.runAsync(
        () => db.select(db.activityChecks).get(),
      ))!;
      expect(rows, hasLength(1));
      expect(rows.single.ownerId, 'signed-in-account');
      expect(rows.single.waterbodyId, 'river');
      expect(rows.single.species, 'Esox lucius');
      expect(rows.single.observedCount, isNull);
      final inputs = jsonDecode(rows.single.inputs) as Map<String, Object?>;
      final presence = inputs['presence_context']! as Map<String, Object?>;
      expect(presence['selected_point'], {
        'latitude': 64.2,
        'longitude': 27.72,
      });
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 1));
    },
  );

  testWidgets(
    'different taxa with the same local name remain distinguishable',
    (tester) async {
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
        localizedNames: {
          'Coregonus lavaretus': {'ru': 'Сиг'},
          'Coregonus maraena': {'ru': 'Сиг'},
        },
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
                  basinSpecies: const [
                    LocalFish('Coregonus lavaretus'),
                    LocalFish('Coregonus maraena'),
                  ],
                  basinName: 'Oulujoki',
                  status: 'unknown',
                  at: DateTime(2026),
                ),
              ),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('ru'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: SingleChildScrollView(
                child: HybridForecastPanel(waterbodyId: 'names'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Oulujoki'));
      await tester.tap(find.textContaining('Oulujoki'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Coregonus lavaretus'), findsOneWidget);
      expect(find.textContaining('Coregonus maraena'), findsOneWidget);
    },
  );

  testWidgets(
    'constant training depth does not create a false activity effect',
    (tester) async {
      final bundle = HybridBundle(
        File('assets/models/hybrid_activity.json').readAsStringSync(),
      );
      final now = DateTime(2026, 6, 1, 14);
      final model = bundle.modelFor('Esox lucius')!;
      final expected = model
          .assess(
            now,
            currentActivityFacts(now, latitude: 64.2, meanDepthM: 9.5),
          )
          .index!
          .round();
      final missingDepth = model
          .assess(now, currentActivityFacts(now, latitude: 64.2))
          .index!
          .round();
      expect(expected, missingDepth);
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
      expect(find.text('$expected'), findsOneWidget);
    },
  );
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
            (ref) => Stream.value(DateTime(2026, 6, 1, 12)),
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
      find.textContaining(
        'Saved forecasts and fishing results remain private on this device.',
      ),
      findsNothing,
    );
    final l = await AppLocalizations.delegate.load(const Locale('en'));
    expect(find.text(l.activityNoChecks), findsNothing);
    await tester.tap(find.byTooltip('Data privacy'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Saved forecasts and fishing results remain private on this device.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining(l.activityNoChecks), findsOneWidget);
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
