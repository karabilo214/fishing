import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:flutter_test/flutter_test.dart';

/// Square ring of [size]° with its south-west corner at (lon, lat).
List<List<double>> square(double lon, double lat, double size) => [
  [lon, lat],
  [lon + size, lat],
  [lon + size, lat + size],
  [lon, lat + size],
  [lon, lat],
];

void main() {
  test('a polygon contains its water but not its island', () {
    final lake = Outline.fromGeoJson({
      'type': 'Polygon',
      'coordinates': [square(24, 61, 0.1), square(24.04, 61.04, 0.02)],
    });

    expect(lake.contains(61.01, 24.01), isTrue);
    expect(lake.contains(61.05, 24.05), isFalse, reason: 'island');
    expect(lake.contains(61.2, 24.01), isFalse);
    expect(lake.bounds.maxLatitude, closeTo(61.1, 1e-9));
  });

  test('a multipolygon contains points in any of its parts', () {
    final lake = Outline.fromGeoJson({
      'type': 'MultiPolygon',
      'coordinates': [
        [square(24, 61, 0.01)],
        [square(25, 62, 0.01)],
      ],
    });

    expect(lake.contains(62.005, 25.005), isTrue);
    expect(lake.contains(61.5, 24.5), isFalse, reason: 'between the parts');
    expect(lake.bounds.minLongitude, 24);
    expect(lake.bounds.maxLongitude, closeTo(25.01, 1e-9));
  });

  test('distance is zero on the water and to the nearest shore outside', () {
    final lake = Outline.fromGeoJson({
      'type': 'Polygon',
      'coordinates': [square(24, 61, 0.1)],
    });
    expect(lake.distanceMeters(61.05, 24.05), 0);
    // 0.1° of latitude north of the shore is about 11.1 km.
    expect(lake.distanceMeters(61.2, 24), closeTo(11120, 30));
  });

  test('rejects geometry that is not a polygon', () {
    for (final geometry in <Map<String, Object?>>[
      {
        'type': 'Point',
        'coordinates': [24, 61],
      },
      {'type': 'Polygon', 'coordinates': <Object?>[]},
      {'type': 'Polygon'},
    ]) {
      expect(() => Outline.fromGeoJson(geometry), throwsFormatException);
    }
  });
}
