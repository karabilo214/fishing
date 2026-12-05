import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/data/waterbody_fish_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Native storage and actual bundled weights, with no network dependency.
/// The zero outcome below is a controlled UI check, never training evidence.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('offline index, frozen forecast and later zero result', (
    tester,
  ) async {
    final db = AppDatabase();
    final waterbody = 'integration-${const Uuid().v4()}';
    final now = DateTime.now();
    final bundle = await tester.runAsync(
      () async => HybridBundle.runtime(
        await rootBundle.loadString('assets/models/activity_runtime.json'),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          hybridBundleProvider.overrideWith((ref) async => bundle!),
          favoritesOwnerProvider.overrideWithValue('guest'),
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
          home: Scaffold(body: SizedBox()),
        ),
      ),
    );
    // Initialize the native database outside the widget scheduler.
    await tester.runAsync(() => db.customSelect('SELECT 1').get());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          hybridBundleProvider.overrideWith((ref) async => bundle!),
          favoritesOwnerProvider.overrideWithValue('guest'),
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
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HybridForecastPanel(
                waterbodyId: waterbody,
                latitude: 64.2,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-fish-Esox lucius')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Future dates:'), findsNothing);
    await tester.ensureVisible(find.text('Save forecast before fishing'));
    await tester.tap(find.text('Save forecast before fishing'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    final before = await tester.runAsync(
      () => (db.select(
        db.activityChecks,
      )..where((r) => r.waterbodyId.equals(waterbody))).getSingle(),
    );
    expect(before, isNotNull);
    final prediction = jsonDecode(before!.prediction) as Map<String, Object?>;
    expect(prediction['index'], inInclusiveRange(10, 85));
    await tester.ensureVisible(find.text('My saved forecasts'));
    await tester.tap(find.text('My saved forecasts'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Add fishing result'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add fishing result'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), '0');
    await tester.enterText(find.byType(TextFormField).at(1), '60');
    await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save result'));
    await tester.pumpAndSettle();
    final after = await tester.runAsync(
      () => (db.select(
        db.activityChecks,
      )..where((r) => r.id.equals(before.id))).getSingle(),
    );
    expect(after!.observedCount, 0);
    expect(after.durationSeconds, 3600);
    expect(after.prediction, before.prediction);
    expect(after.inputs, before.inputs);
    expect(after.modelVersion, before.modelVersion);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await (db.delete(
        db.activityChecks,
      )..where((r) => r.waterbodyId.equals(waterbody))).go();
      await db.close();
    });
  });
}
