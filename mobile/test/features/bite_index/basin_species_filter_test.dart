import 'package:fishtactix/features/bite_index/domain/basin_species_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('up to ten species retain low and unknown indices', () {
    final input = <double?>[null, 10, 50, 50.1, 51, 85, 20, 30, 40, 49];
    expect(filterBasinSpecies(input, (value) => value), input);
  });
  test('large lists keep only displayed values above fifty', () {
    final input = <double?>[
      null,
      10,
      20,
      30,
      40,
      49,
      50,
      50.01,
      50.49,
      50.5,
      85,
    ];
    expect(filterBasinSpecies(input, (value) => value), [50.5, 85]);
  });
  test('large list without favourable species becomes empty', () {
    expect(
      filterBasinSpecies(List<double>.filled(11, 50), (value) => value),
      isEmpty,
    );
  });
}
