import 'dart:convert';

import 'package:fishtactix/core/theme/app_theme.dart';
import 'package:fishtactix/features/legal/data/data_sources_repository.dart';
import 'package:fishtactix/features/legal/presentation/sources_licenses_screen.dart';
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
    if (key != DataSourcesRepository.assetPath) {
      throw StateError('Unexpected asset');
    }
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(source)));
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
      expect(bundle.requested, [DataSourcesRepository.assetPath]);
      expect(opened, isEmpty);
      expect(find.text('Introduction-$language'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Description-$language'), 200);
      expect(find.text('Weather-$language'), findsOneWidget);
      expect(find.text('MET Norway'), findsOneWidget);
      expect(find.text('Description-$language'), findsOneWidget);
      expect(find.text('Status-$language'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('ships all 27 source notices offline in all four languages', (
    tester,
  ) async {
    final sources = await tester.runAsync(
      () => DataSourcesRepository(rootBundle).load(),
    );
    expect(sources, isNotNull);
    expect(sources!.sections, hasLength(8));
    final entries = sources.sections.expand((section) => section.entries);
    expect(entries.map((entry) => entry.id).toSet(), {
      'met-norway',
      'fmi',
      'nasa-power',
      'syke-temperature',
      'usgs',
      'openfreemap',
      'openmaptiles',
      'openstreetmap',
      'geoapify',
      'google-routes',
      'hydrolakes',
      'syke-depths',
      'nve',
      'globathy',
      'catalogue-of-life',
      'fishbase',
      'gbif',
      'wikimedia',
      'copernicus',
      'google-sign-in',
      'sentry',
      'openai',
      'anthropic',
      'research-register',
      'astronomy-methods',
      'mobile-software',
      'server-software',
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
      final introduction = find.text(
        sources.introduction.forLanguage(language),
      );
      // Large production assets decode on an isolate, outside the fake clock.
      for (
        var attempt = 0;
        attempt < 100 && introduction.evaluate().isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pumpAndSettle();
      }
      expect(introduction, findsOneWidget);
      for (final entry in entries) {
        expect(entry.description.forLanguage(language), isNotEmpty);
        expect(entry.status.forLanguage(language), isNotEmpty);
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
