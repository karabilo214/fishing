import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:fishtactix/features/recommendations/domain/waterbody_ranking.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ranking_fixtures.dart';
import 'recommendation_fixtures.dart';

SuggestedWaterbody _lake(String id) => SuggestedWaterbody(
  id: id,
  name: id,
  kind: 'lake',
  areaM2: null,
  latitude: null,
  longitude: null,
  distanceM: null,
  favorite: false,
);

void main() {
  test(
    'candidate order does not affect context; daily and ranking keys differ',
    () {
      expect(
        rankingScope(),
        rankingScope(ids: [otherWaterbody, testWaterbody]),
      );
      expect(
        rankingScope().key,
        isNot(
          const RecommendationScope(
            userId: testOwner,
            waterbodyId: testWaterbody,
            date: '2026-12-02',
            timezone: 'UTC',
            language: 'en',
          ).key,
        ),
      );
      expect(rankingScope(), isNot(rankingScope(owner: otherWaterbody)));
    },
  );
  test('preserves model order and shows excluded candidates separately', () {
    final answer = WaterbodyRanking.fromJson(
      rankingScope(),
      rankingDelivery(excluded: true),
    );
    expect(
      answer
          .order([_lake(testWaterbody), _lake(otherWaterbody)])
          .map((w) => w.id),
      [otherWaterbody],
    );
    expect(answer.excluded.single.waterbodyId, testWaterbody);
    expect(answer.ranking.single.confidence, .65);
    expect(answer.credits, ['Weather fixture · CC BY 4.0']);
  });
  test('rejects missing, duplicated and foreign candidates '
      'or prohibited recommendations', () {
    for (final mutate in <void Function(Map<String, Object?>)>[
      (data) => (data['ranking']! as List).removeLast(),
      (data) =>
          (data['ranking']! as List).add((data['ranking']! as List).first),
      (data) =>
          ((data['ranking']! as List).first as Map)['waterbody_id'] = testOwner,
      (data) => ((data['ranking']! as List).first as Map)['regulations'] =
          'prohibited',
      (data) => ((data['ranking']! as List).first as Map)['confidence'] = 65,
      (data) => data['status'] = 'unavailable',
    ]) {
      final data = rankingDelivery();
      mutate(data);
      expect(
        () => WaterbodyRanking.fromJson(rankingScope(), data),
        throwsFormatException,
      );
    }
  });
  test(
    'unknown validity is not current and all-excluded analysis has no hero',
    () {
      final data = rankingDelivery(excluded: true);
      (data['excluded']! as List).addAll(data['ranking']! as List);
      data['ranking'] = <Object?>[];
      data['status'] = 'unavailable';
      data['valid_until'] = null;
      final answer = WaterbodyRanking.fromJson(rankingScope(), data);
      expect(
        answer.order([_lake(testWaterbody), _lake(otherWaterbody)]),
        isEmpty,
      );
      expect(
        SavedRecommendation(
          answer: answer,
          confirmedCurrent: true,
          checkedAt: null,
        ).isCurrent(DateTime.utc(2026)),
        isFalse,
      );
    },
  );
}
