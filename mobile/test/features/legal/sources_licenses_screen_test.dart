import 'dart:convert';

import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/legal/data/data_sources_repository.dart';
import 'package:fishtactix/features/legal/presentation/sources_licenses_screen.dart';
import 'package:fishtactix/features/species/data/species_photos.dart';
import 'package:fishtactix/l10n/generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'data_sources_fixture.dart';

class SourcesBundle extends CachingAssetBundle {
  new(this.source);
  final String source;
  final requested = <String>[];

  @override
  Future<ByteData> load(String key) async {
    requested.add(key);
    final content = switch (key) {
      DataSourcesRepository.assetPath => source,
      SpeciesPhotos.manifestAsset =>
        '''
[{
  "scientific_name":"Ballerus ballerus",
  "file":"ballerus_ballerus.png",
  "title":"Zope in profile",
  "credit":"Daderot",
  "source":"https://example.org/photo",
  "license":"CC BY-SA 4.0",
  "license_url":"https://creativecommons.org/licenses/by-sa/4.0/",
  "orientation_adjusted": true
}]
''',
      _ => throw StateError('Unexpected asset'),
    };
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(content)));
  }
}

void main() {
  Future<void> show(
    WidgetTester tester, {
    required AssetBundle bundle,
    required Future<bool> Function(Uri) openLink,
    String language = 'en',
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: bundle,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: Locale(language),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: SourcesLicensesScreen(openLink: openLink),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final language in ['en', 'ru', 'uk', 'de']) {
    testWidgets('reads bundled notices offline in $language with large text', (
      tester,
    ) async {
      final bundle = SourcesBundle(jsonEncode(sourcesFixture()));
      final opened = <Uri>[];
      await show(
        tester,
        bundle: bundle,
        language: language,
        scale: 2,
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      expect(bundle.requested, [
        DataSourcesRepository.assetPath,
        SpeciesPhotos.manifestAsset,
      ]);
      expect(opened, isEmpty);
      expect(find.text('Introduction-$language'), findsNothing);
      await tester.scrollUntilVisible(find.text('License-$language'), 200);
      expect(find.text('Weather-$language'), findsOneWidget);
      expect(find.text('MET Norway'), findsOneWidget);
      expect(find.text('Description-$language'), findsNothing);
      expect(find.text('License-$language'), findsOneWidget);
      expect(find.text('Status-$language'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ships all 16 source notices offline in all four languages', (
    tester,
  ) async {
    final sources = await tester.runAsync(
      () => DataSourcesRepository(rootBundle).load(),
    );
    expect(sources, isNotNull);
    expect(sources!.sections, hasLength(5));
    final entries = sources.sections.expand((section) => section.entries);
    expect(entries.map((entry) => entry.id).toSet(), {
      'met-norway',
      'fmi',
      'nasa-power',
      'syke-temperature',
      'openmaptiles',
      'openstreetmap',
      'geoapify',
      'google-routes',
      'hydrolakes',
      'syke-depths',
      'nve',
      'catalogue-of-life',
      'fishbase',
      'gbif',
      'wikimedia',
      'copernicus',
    });
    for (final language in ['en', 'ru', 'uk', 'de']) {
      final opened = <Uri>[];
      await show(
        tester,
        bundle: rootBundle,
        language: language,
        openLink: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      expect(opened, isEmpty);
      final loaded = find.text(
        sources.sections.first.title.forLanguage(language),
      );
      // Large production assets decode on an isolate, outside the fake clock.
      for (
        var attempt = 0;
        attempt < 100 && loaded.evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pumpAndSettle();
      }
      expect(loaded, findsOneWidget);
      expect(
        find.text(sources.introduction.forLanguage(language)),
        findsNothing,
      );
      for (final entry in entries) {
        expect(entry.description.forLanguage(language), isNotEmpty);
        expect(entry.status.forLanguage(language), isNotEmpty);
        expect(entry.license!.forLanguage(language), isNotEmpty);
      }
      await tester.tap(find.byKey(const ValueKey('sources-website')));
      await tester.pumpAndSettle();
      expect(
        opened.single.toString(),
        language == 'en'
            ? 'https://fishtactix.com/sources'
            : 'https://fishtactix.com/sources/$language',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('opens external links only after explicit taps', (tester) async {
    final opened = <Uri>[];
    await show(
      tester,
      bundle: SourcesBundle(jsonEncode(sourcesFixture())),
      openLink: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    final website = find.byKey(const ValueKey('sources-website'));
    expect(tester.getSize(website).height, greaterThanOrEqualTo(56));
    await tester.tap(website);
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://fishtactix.com/sources')]);
    final licence = find.text('Licence');
    await tester.scrollUntilVisible(licence, 200);
    await tester.tap(licence);
    await tester.pumpAndSettle();
    expect(opened.last, Uri.parse('https://example.org/licence'));
    expect(opened, hasLength(2));
  });

  testWidgets('opens the bundled Flutter package licence page', (tester) async {
    await show(
      tester,
      bundle: SourcesBundle(jsonEncode(sourcesFixture())),
      openLink: (_) async => throw StateError('No external link expected'),
    );
    final button = find.byKey(const ValueKey('sources-software-licenses'));
    expect(tester.getSize(button).height, greaterThanOrEqualTo(56));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('FishTactix'), findsOneWidget);
  });

  testWidgets('the fish photo section links to the source and the license', (
    tester,
  ) async {
    final opened = <Uri>[];
    await show(
      tester,
      bundle: SourcesBundle(jsonEncode(sourcesFixture())),
      openLink: (uri) async {
        opened.add(uri);
        return true;
      },
    );
    final section = find.text('Fish photographs');
    await tester.scrollUntilVisible(section, 150);
    await tester.tap(section);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Zope in profile\nDaderot\nCropped and background removed.\n'
        'Orientation adjusted.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Ballerus ballerus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CC BY-SA 4.0'));
    await tester.pumpAndSettle();
    expect(opened.map((uri) => uri.toString()), [
      'https://example.org/photo',
      'https://creativecommons.org/licenses/by-sa/4.0/',
    ]);
  });

  testWidgets('malformed asset has an honest error and keeps website access', (
    tester,
  ) async {
    await show(
      tester,
      bundle: SourcesBundle('{}'),
      openLink: (_) async => true,
    );
    expect(
      find.text('The bundled source list could not be loaded.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('sources-website')), findsOneWidget);
    expect(find.text('MET Norway'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed link launch reports a generic error', (tester) async {
    await show(
      tester,
      bundle: SourcesBundle(jsonEncode(sourcesFixture())),
      openLink: (_) async => false,
    );
    await tester.tap(find.byKey(const ValueKey('sources-website')));
    await tester.pumpAndSettle();
    expect(find.text('The link could not be opened.'), findsOneWidget);
  });
}
