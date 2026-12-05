import 'package:fishtactix/core/widgets/fish_icon.dart';
import 'package:fishtactix/features/species/data/species_photos.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/species/presentation/species_portrait.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only licensed photos of listed fish are bundled', () async {
    final photos = await SpeciesPhotos.load(rootBundle);
    final approved = AnglingWater.values.expand(anglingSpecies).toSet();
    expect(photos.keys, unorderedEquals(approved));
    expect(
      photos.values.map((photo) => photo.asset).toSet(),
      hasLength(approved.length),
    );
    for (final photo in photos.values) {
      expect(approved, contains(photo.scientificName));
      expect(photo.source.scheme, 'https');
      expect(photo.credit, isNotEmpty);
      expect(photo.licenseUrl.host, 'creativecommons.org');
      expect(
        (await rootBundle.load(photo.asset)).lengthInBytes,
        greaterThan(0),
      );
    }
  });

  testWidgets(
    'portrait uses the available image and falls back to the fish mark',
    (tester) async {
      const photographed = ValueKey('photographed');
      const missing = ValueKey('missing');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                SpeciesPortrait(
                  key: photographed,
                  scientificName: 'Esox lucius',
                  iconSize: 28,
                  width: 56,
                  height: 32,
                ),
                SpeciesPortrait(
                  key: missing,
                  scientificName: 'Cottus gobio',
                  iconSize: 28,
                  width: 56,
                  height: 32,
                ),
              ],
            ),
          ),
        ),
      );
      final bundle = DefaultAssetBundle.of(
        tester.element(find.byKey(photographed)),
      );
      await tester.runAsync(() async {
        final photos = await SpeciesPhotos.load(bundle);
        expect(photos, contains('Esox lucius'));
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(photographed),
          matching: find.byKey(
            const ValueKey('assets/fish/species/esox_lucius.png'),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(missing),
          matching: find.byType(FishIcon),
        ),
        findsOneWidget,
      );
    },
  );
}
