import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/features/bite_index/data/hybrid_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final model = File('assets/models/hybrid_activity.json').readAsStringSync();
  final labels =
      (jsonDecode(File('assets/models/fish_names.json').readAsStringSync())
              as Map<String, Object?>)['names']!
          as Map<String, Object?>;
  final bundle = HybridBundle(model, localizedNames: labels);

  test('Russian names use Cyrillic for all Oulujoki basin species', () {
    const species = [
      'Abramis brama',
      'Alburnus alburnus',
      'Alpinocottus poecilopus',
      'Anguilla anguilla',
      'Barbatula barbatula',
      'Carassius carassius',
      'Coregonus albula',
      'Coregonus lavaretus',
      'Cottus gobio',
      'Esox lucius',
      'Gasterosteus aculeatus',
      'Gymnocephalus cernua',
      'Lampetra fluviatilis',
      'Lampetra planeri',
      'Leuciscus idus',
      'Leuciscus leuciscus',
      'Lota lota',
      'Myoxocephalus quadricornis',
      'Osmerus eperlanus',
      'Perca fluviatilis',
      'Petromyzon marinus',
      'Phoxinus phoxinus',
      'Pungitius pungitius',
      'Rutilus rutilus',
      'Salmo salar',
      'Salmo trutta',
      'Salvelinus alpinus',
      'Sander lucioperca',
      'Thymallus thymallus',
    ];
    for (final name in species) {
      final label = bundle.displayName(name, 'ru_RU');
      expect(label, matches('[А-Яа-яЁё]'), reason: name);
      expect(label, isNot(matches('[A-Za-z]')), reason: name);
    }
  });

  test(
    'missing local names keep scientific identity without English fallback',
    () {
      final legacy = HybridBundle(model);
      expect(
        legacy.displayName('Alpinocottus poecilopus', 'ru'),
        'Alpinocottus poecilopus',
      );
      expect(
        legacy.displayName('Anguilla anguilla', 'ru'),
        'Anguilla anguilla',
      );
      expect(bundle.displayName('Unknown species', 'ru'), 'Unknown species');
      expect(bundle.displayName('Anguilla anguilla', 'uk'), 'Вугор');
    },
  );

  test('display dictionary does not change the prediction version', () {
    expect(bundle.version, HybridBundle(model).version);
  });
}
