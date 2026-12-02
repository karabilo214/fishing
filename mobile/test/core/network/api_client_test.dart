import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

void main() {
  late FakeAdapter adapter;
  late MemoryTokenStore store;
  late int expiredCalls;
  late ApiClient client;

  SessionTokens tokens(String access, String refresh, {Duration? ttl}) =>
      SessionTokens(
        accessToken: access,
        accessTokenExpiresAt: DateTime.now().add(
          ttl ?? const Duration(minutes: 30),
        ),
        refreshToken: refresh,
        refreshTokenExpiresAt: DateTime.now().add(const Duration(days: 60)),
        deviceId: 'device-1',
      );

  setUp(() {
    adapter = FakeAdapter();
    store = MemoryTokenStore();
    expiredCalls = 0;
    client = buildApiClient(
      environment: const AppEnvironment(
        env: AppEnv.dev,
        apiBaseUrl: 'http://test/api/v1',
      ),
      store: store,
      onSessionExpired: () async => expiredCalls++,
      adapter: adapter,
    );
  });

  test('sends the access token and a request id', () async {
    store.tokens = tokens('access-1', 'refresh-1');
    adapter.on(
      'GET',
      '/profile',
      (o) => json(200, {'data': <String, Object?>{}}),
    );

    await client.get('/profile');

    final request = adapter.requests.single;
    expect(request.headers['Authorization'], 'Bearer access-1');
    expect(request.headers['X-Request-Id'], startsWith('m-'));
  });

  test('turns problem details into ApiFailure with the stable code', () async {
    adapter.on(
      'POST',
      '/auth/login',
      (o) => json(
        422,
        {
          'status': 422,
          'code': 'validation_failed',
          'title': 'Validation failed',
          'errors': {
            'email': ['The email field is required.'],
          },
        },
        headers: {'X-Request-Id': 'req-1'},
      ),
    );

    await expectLater(
      client.post('/auth/login', data: <String, Object?>{}),
      throwsA(
        isA<ApiFailure>()
            .having((f) => f.code, 'code', 'validation_failed')
            .having((f) => f.errors['email'], 'errors', isNotEmpty)
            .having((f) => f.requestId, 'requestId', 'req-1'),
      ),
    );
  });

  test('reports a missing connection as NetworkFailure', () async {
    await expectLater(client.get('/unrouted'), throwsA(isA<NetworkFailure>()));
  });

  test('refreshes once on 401 and retries the request', () async {
    store.tokens = tokens('old-access', 'refresh-1');
    adapter
      ..on(
        'GET',
        '/profile',
        (o) => o.headers['Authorization'] == 'Bearer new-access'
            ? json(200, {'data': 'ok'})
            : json(401, {'status': 401, 'code': 'unauthenticated'}),
      )
      ..on(
        'POST',
        '/auth/token/refresh',
        (o) => json(200, {'data': tokensJson('new-access', 'refresh-2')}),
      );

    final result = await client.get('/profile');

    expect(result['data'], 'ok');
    expect(store.tokens!.refreshToken, 'refresh-2');
  });

  test('parallel 401s trigger a single refresh', () async {
    store.tokens = tokens('old-access', 'refresh-1');
    var refreshes = 0;
    adapter
      ..on(
        'GET',
        '/a',
        (o) => o.headers['Authorization'] == 'Bearer new-access'
            ? json(200, {'data': 'a'})
            : json(401, {'status': 401, 'code': 'unauthenticated'}),
      )
      ..on(
        'GET',
        '/b',
        (o) => o.headers['Authorization'] == 'Bearer new-access'
            ? json(200, {'data': 'b'})
            : json(401, {'status': 401, 'code': 'unauthenticated'}),
      )
      ..on('POST', '/auth/token/refresh', (o) {
        refreshes++;
        return json(200, {'data': tokensJson('new-access', 'refresh-2')});
      });

    final results = await Future.wait([client.get('/a'), client.get('/b')]);

    expect(results.map((r) => r['data']), ['a', 'b']);
    expect(refreshes, 1);
  });

  test(
    'refreshes proactively when the access token is about to expire',
    () async {
      store.tokens = tokens('old-access', 'refresh-1', ttl: Duration.zero);
      adapter
        ..on(
          'POST',
          '/auth/token/refresh',
          (o) => json(200, {'data': tokensJson('new-access', 'refresh-2')}),
        )
        ..on(
          'GET',
          '/profile',
          (o) => json(200, {'data': o.headers['Authorization']}),
        );

      final result = await client.get('/profile');

      expect(result['data'], 'Bearer new-access');
    },
  );

  test('signs out when the refresh token is rejected', () async {
    store.tokens = tokens('old-access', 'refresh-1');
    adapter
      ..on(
        'GET',
        '/profile',
        (o) => json(401, {'status': 401, 'code': 'unauthenticated'}),
      )
      ..on(
        'POST',
        '/auth/token/refresh',
        (o) => json(401, {'status': 401, 'code': 'auth_invalid_refresh_token'}),
      );

    await expectLater(client.get('/profile'), throwsA(isA<ApiFailure>()));
    expect(store.tokens, isNull);
    expect(expiredCalls, 1);
  });

  test(
    'keeps the session when the refresh fails because of the network',
    () async {
      store.tokens = tokens('old-access', 'refresh-1', ttl: Duration.zero);
      adapter.on('GET', '/profile', (o) => json(200, {'data': 'ok'}));

      await client.get('/profile');

      expect(store.tokens!.refreshToken, 'refresh-1');
      expect(expiredCalls, 0);
    },
  );

  test('sends the Idempotency-Key header', () async {
    adapter.on(
      'PATCH',
      '/profile',
      (o) => json(200, {'data': <String, Object?>{}}),
    );

    await client.patch(
      '/profile',
      data: <String, Object?>{},
      idempotencyKey: 'key-123',
    );

    expect(adapter.requests.single.headers['Idempotency-Key'], 'key-123');
  });
  for (final responseStatus in [200, 401]) {
    test(
      'late refresh $responseStatus cannot overwrite or expire a new login',
      () async {
        store.tokens = tokens(
          'old-access',
          'old-refresh',
          ttl: const Duration(seconds: -1),
        );
        adapter
          ..on('POST', '/auth/token/refresh', (_) {
            store.tokens = tokens('new-access', 'new-refresh');
            return json(
              responseStatus,
              responseStatus == 200
                  ? {'data': tokensJson('stale-access', 'stale-refresh')}
                  : {
                      'status': 401,
                      'code': 'auth_invalid_token',
                      'title': 'Expired',
                    },
            );
          })
          ..on(
            'GET',
            '/profile',
            (_) => json(200, {'data': <String, Object?>{}}),
          );
        await client.get('/profile');
        expect(store.tokens?.refreshToken, 'new-refresh');
        expect(expiredCalls, 0);
      },
    );
  }
}
