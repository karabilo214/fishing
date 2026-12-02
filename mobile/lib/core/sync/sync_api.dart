import 'dart:convert';

import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/sync/sync_models.dart';

/// Server sync endpoints (docs/OFFLINE_SYNC.md).
class SyncApi {
  const new(this._client);

  static const maxPush = 100;

  final ApiClient _client;

  Future<List<PushResult>> push(
    List<OutboxData> operations, {
    String? accountId,
  }) async {
    final response = await _client.post(
      '/sync/push',
      accountId: accountId,
      data: {
        'operations': [
          for (final op in operations)
            {
              'op_id': op.opId,
              'entity': op.entity,
              'id': op.recordId,
              'action': op.action,
              'base_version': op.baseVersion,
              'data': jsonDecode(op.data),
            },
        ],
      },
    );
    final data = response['data']! as Map<String, Object?>;

    return [
      for (final result in data['results']! as List<Object?>)
        PushResult.fromJson(result! as Map<String, Object?>),
    ];
  }

  Future<PullPage> pull(
    String cursor, {
    int limit = 200,
    String? accountId,
  }) async {
    final response = await _client.get(
      '/sync/pull',
      accountId: accountId,
      query: {'cursor': cursor, 'limit': limit},
    );
    final data = response['data']! as Map<String, Object?>;

    return PullPage(
      changes: [
        for (final change in data['changes']! as List<Object?>)
          SyncChange.fromJson(change! as Map<String, Object?>),
      ],
      cursor: data['cursor']! as String,
      hasMore: data['has_more']! as bool,
    );
  }
}
