Map<String, Object?> delivery({
  String? until = '2026-12-02T13:00:00Z',
  int units = 1,
}) => {
  'recommendation': {
    'schema_version': 'ai-output/v2',
    'task_type': 'DAILY_RECOMMENDATION',
    'status': 'partial',
    'data_quality': 'partial',
    'recommendations': [
      {
        'id': 'advice-1',
        'title': 'Try a slower presentation',
        'reason': 'A conditional interpretation of the supplied conditions.',
        'confidence': 0.65,
        'warnings': <String>[],
        'source_ids': <String>[],
        'tackle_ids': <String>[],
        'zone_ids': <String>[],
        'fact_claim_ids': <String>[],
      },
    ],
    'missing_data': ['regulations', 'route'],
    'valid_until': '2026-12-02T14:00:00Z',
    'fact_claims': <Object?>[],
  },
  'cache_valid_until': until,
  'task_version': 'fixture/v1',
  'cached': false,
  'checked_at': '2026-12-02T12:00:00Z',
  'regulations': 'unknown',
  'warnings': ['ai_interpretation_not_guaranteed', 'legality_unconfirmed'],
  'quota_units': units,
};

const testOwner = '11111111-1111-4111-8111-111111111111';
const testWaterbody = '22222222-2222-4222-8222-222222222222';
const testOperation = '33333333-3333-4333-8333-333333333333';

Map<String, Object?> operation(String status, {Object? result}) => {
  'id': testOperation,
  'type': 'ai.daily_recommendation',
  'status': status,
  'result': result,
  'error': status == 'failed'
      ? {'code': 'ai_provider_unavailable', 'title': 'Private server text'}
      : null,
};
