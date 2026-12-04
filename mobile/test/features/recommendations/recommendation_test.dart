import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'recommendation_fixtures.dart';

void main() {
  test(
    'selected point is exact and isolated from catalog and nearby scopes',
    () {
      RecommendationScope at(double latitude) => RecommendationScope(
        userId: testOwner,
        waterbodyId: testWaterbody,
        date: '2026-12-02',
        timezone: 'UTC',
        language: 'en',
        selectedPoint: (latitude: latitude, longitude: 24.123456),
      );
      const catalog = RecommendationScope(
        userId: testOwner,
        waterbodyId: testWaterbody,
        date: '2026-12-02',
        timezone: 'UTC',
        language: 'en',
      );
      expect(at(61.123451), isNot(at(61.123452)));
      expect(at(61.123451).key, isNot(catalog.key));
      expect(at(61.123451).query['selected_point'], {
        'latitude': 61.123451,
        'longitude': 24.123456,
      });
      expect(catalog.query.containsKey('selected_point'), isFalse);
      expect(catalog.key, '["$testWaterbody","2026-12-02","UTC","en"]');
    },
  );
  test(
    'keeps model confidence subjective and uses the server freshness bound',
    () {
      final answer = RecommendationAnswer.fromJson(delivery());
      expect(answer.advice.single.confidence, .65);
      expect(answer.effectiveUntil, DateTime.utc(2026, 12, 2, 13));
      final old = delivery()..remove('cache_valid_until');
      expect(RecommendationAnswer.fromJson(old).effectiveUntil, isNull);
    },
  );
  test('rejects prohibited advice and out-of-range confidence', () {
    final prohibited = delivery()..['regulations'] = 'prohibited';
    expect(
      () => RecommendationAnswer.fromJson(prohibited),
      throwsFormatException,
    );
    final bad = delivery();
    final body = bad['recommendation']! as Map<String, Object?>;
    final rows = body['recommendations']! as List<Map<String, Object?>>;
    rows.single['confidence'] = 1.1;
    expect(() => RecommendationAnswer.fromJson(bad), throwsFormatException);
  });
  test('scope identity includes the owner, period, time zone and language', () {
    const a = RecommendationScope(
      userId: testOwner,
      waterbodyId: testWaterbody,
      date: '2026-12-02',
      timezone: 'UTC',
      language: 'en',
    );
    const b = RecommendationScope(
      userId: testOwner,
      waterbodyId: testWaterbody,
      date: '2026-12-02',
      timezone: 'UTC',
      language: 'en',
    );
    const other = RecommendationScope(
      userId: 'other',
      waterbodyId: testWaterbody,
      date: '2026-12-02',
      timezone: 'UTC',
      language: 'en',
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(other));
    expect(RecommendationScope.day(DateTime(2026, 12, 32)), '2027-01-01');
  });
}
