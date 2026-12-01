import 'package:fishtactix/features/bite_index/domain/basin_species_filter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('up to ten species retain low and unknown indices', () {
    final input = <double?>[null, 10, 50, 50.1, 51, 85, 20, 30, 40, 49];
    expect(filterBasinSpecies(input, (value) => value), [
      85,
      51,
      50.1,
      50,
      49,
      40,
      30,
      20,
      10,
      null,
    ]);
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
    expect(filterBasinSpecies(input, (value) => value), [85, 50.5]);
  });
  test('large list without favourable species becomes empty', () {
    expect(
      filterBasinSpecies(List<double>.filled(11, 50), (value) => value),
      isEmpty,
    );
  });
  test('equal indices preserve source order without mutating the input', () {
    final input = [('first', 85.0), ('second', 85.0), ('third', 90.0)];
    final result = filterBasinSpecies(input, (entry) => entry.$2);
    expect(result.map((entry) => entry.$1), ['third', 'first', 'second']);
    expect(input.first.$1, 'first');
  });
}
