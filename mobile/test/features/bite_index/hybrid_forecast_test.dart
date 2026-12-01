import 'dart:io';

import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:fishtactix/features/bite_index/presentation/hybrid_forecast.dart';
import 'package:fishtactix/features/favorites/data/favorites_repository.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
    expect(find.text('Pike'), findsOneWidget);
    expect(find.text('Perch'), findsOneWidget);
    expect(find.text('Outside training conditions'), findsNWidgets(2));
    await tester.tap(find.text('Pike'));
    await tester.pumpAndSettle();
    expect(find.text('Checks on real fishing observations'), findsOneWidget);
    expect(find.textContaining('Other lakes: 50 observations'), findsOneWidget);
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
    final input = tester.widget<EditableText>(find.byType(EditableText));
    expect(input.controller.text, isEmpty);
  });
}
