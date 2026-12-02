import 'package:fishtactix/features/recommendations/domain/waterbody_ranking.dart';

import 'recommendation_fixtures.dart';

const otherWaterbody = '44444444-4444-4444-8444-444444444444';
WaterbodyRankingScope rankingScope({
  String owner = testOwner,
  List<String>? ids,
  String date = '2026-12-02',
}) => WaterbodyRankingScope(
  userId: owner,
  waterbodyIds: ids ?? [testWaterbody, otherWaterbody],
  date: date,
  timezone: 'UTC',
  language: 'en',
);
Map<String, Object?> rankingDelivery({
  bool excluded = false,
  String? until = '2026-12-02T13:00:00Z',
  int units = 1,
}) => {
  'ranking': <Object?>[
    {
      'waterbody_id': otherWaterbody,
      'regulations': 'unknown',
      'title': 'Conditional choice',
      'reason': 'Conditions may suit a slower approach.',
      'confidence': 0.65,
      'warnings': <String>[],
    },
    if (!excluded)
      {
        'waterbody_id': testWaterbody,
        'regulations': 'allowed',
        'title': 'Alternative',
        'reason': 'A different interpretation of the supplied conditions.',
        'confidence': null,
        'warnings': <String>[],
      },
  ],
  'excluded': <Object?>[
    if (excluded)
      {
        'waterbody_id': testWaterbody,
        'regulations': 'prohibited',
        'reason': 'Fishing is prohibited in the checked rules.',
      },
  ],
  'sources': [
    {
      'id': 'candidate_2_weather.met',
      'attribution': 'Weather fixture',
      'licence': 'CC BY 4.0',
    },
  ],
  'status': 'partial',
  'data_quality': 'partial',
  'missing_data': ['candidate_2_regulations'],
  'valid_until': until,
  'checked_at': '2026-12-02T12:00:00Z',
  'quota_units': units,
};
Map<String, Object?> rankingOperation(String status) => {
  ...operation(status, result: rankingDelivery()),
  'type': 'ai.waterbody_ranking',
};
