import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/units/display_units.dart';
import 'package:fishtactix/core/units/measurement_formatter.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/presentation/waterbody_card.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/fake_adapter.dart';

Map<String, Object?> namedWaterbody() => {
  'id': '11111111-1111-4111-8111-111111111111',
  'name': 'Original source name',
  'distance_m': null,
  'names': {
    'ru': 'Название из источника',
    'en': 'Source English name',
    'de': 'Quellenname',
    'uk': 'Назва з джерела',
  },
  'name_sources': {
    for (final language in ['ru', 'en', 'de', 'uk'])
      language: {
        'id': 'osm_names_test',
        'record': 'way:123',
        'licence': 'ODbL-1.0',
        'attribution': '© OpenStreetMap contributors',
      },
  },
};

void main() {
  testWidgets('cached source names follow RU EN DE UK without a new request', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final http = FakeAdapter();
    final summary = WaterbodySummary.fromJson(namedWaterbody());
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        apiClientProvider.overrideWithValue(
          ApiClient(Dio()..httpClientAdapter = http),
        ),
      ],
    );
    var locale = const Locale('ru');
    late StateSetter change;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: StatefulBuilder(
          builder: (context, setState) {
            change = setState;
            return MaterialApp(
              locale: locale,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Builder(
                    builder: (context) => WaterbodyCard(
                      summary: summary,
                      depths: WaterbodyDepths.fromJson({
                        'mode': 'C',
                        'zones': {
                          'type': 'FeatureCollection',
                          'features': <Object?>[],
                        },
                      }),
                      format: MeasurementFormatter(
                        units: const DisplayUnits(),
                        l10n: AppLocalizations.of(context),
                      ),
                      onClose: () {},
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    try {
      for (final entry in {
        'ru': 'Название из источника',
        'en': 'Source English name',
        'de': 'Quellenname',
        'uk': 'Назва з джерела',
      }.entries) {
        change(() => locale = Locale(entry.key));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text('Original source name'), findsNothing);
        expect(http.requests, isEmpty);
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await db.close();
    }
  });
}
