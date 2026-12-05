import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fishtactix/core/auth/session_tokens.dart';
import 'package:fishtactix/core/auth/token_store.dart';
import 'package:fishtactix/core/config/app_environment.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/network/public_http_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_adapter.dart';

void main() {
  late FakeAdapter adapter;
  late MemoryTokenStore store;
  late int expiredCalls;
  late int epoch;
  late ApiClient client;
  const environment = AppEnvironment(
    env: AppEnv.dev,
    apiBaseUrl: 'http://test/api/v1',
  );

  SessionTokens tokens(
    String access,
    String refresh, {
    Duration? ttl,
    String device = 'device-1',
  }) => SessionTokens(
    accessToken: access,
    accessTokenExpiresAt: DateTime.now().add(
      ttl ?? const Duration(minutes: 30),
    ),
    refreshToken: refresh,
    refreshTokenExpiresAt: DateTime.now().add(const Duration(days: 60)),
    deviceId: device,
  );

  setUp(() {
    adapter = FakeAdapter();
    store = MemoryTokenStore();
    expiredCalls = 0;
    epoch = 0;
    client = buildApiClient(
      environment: environment,
      store: store,
      onSessionExpired: () async => expiredCalls++,
      adapter: adapter,
      sessionEpoch: () => epoch,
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

  test(
    'authenticated client rejects destinations outside the API origin',
    () async {
      store.tokens = tokens('old-access', 'old-refresh');
      for (final url in [
        'https://images.example.invalid/picture',
        'http://test:8080/api/v1/profile',
        'https://test/api/v1/profile',
      ]) {
        await expectLater(client.get(url), throwsA(isA<AppFailure>()));
      }
      expect(adapter.requests, isEmpty);
    },
  );

  test(
    'public downloads carry no session headers and do not retry a 401',
    () async {
      store.tokens = tokens('old-access', 'old-refresh');
      final publicHttp = PublicHttpClient(environment, adapter: adapter);
      addTearDown(publicHttp.close);
      const image = 'https://images.example.invalid/picture';
      adapter.on('GET', image, (options) {
        expect(options.headers, isEmpty);
        expect(options.followRedirects, isFalse);
        return json(401, {'status': 401});
      });
      await expectLater(publicHttp.getBytes(image), throwsA(isA<ApiFailure>()));
      expect(adapter.requests, hasLength(1));
      expect(expiredCalls, 0);
      expect(store.tokens?.accessToken, 'old-access');
    },
  );

  test(
    'private media uses the same protected session and can replay multipart',
    () async {
      store.tokens = tokens('old-access', 'refresh-1');
      final bodies = <FormData>[];
      adapter
        ..on('POST', '/media/upload', (options) {
          expect(options.followRedirects, isFalse);
          final body = options.data! as FormData;
          expect(body.isFinalized, isTrue);
          bodies.add(body);
          return options.headers['Authorization'] == 'Bearer new-access'
              ? json(200, {'data': 'ok'})
              : json(401, {'status': 401, 'code': 'unauthenticated'});
        })
        ..on('POST', '/auth/token/refresh', (_) {
          return json(200, {'data': tokensJson('new-access', 'refresh-2')});
        });
      final response = await client.media.post<Object?>(
        '/media/upload',
        data: FormData.fromMap({'photo': 'test'}),
      );
      expect(response.data, {'data': 'ok'});
      expect(bodies, hasLength(2));
      expect(identical(bodies.first, bodies.last), isFalse);
      expect(bodies.first.fields, bodies.last.fields);
      await expectLater(
        client.media.get<Object?>('https://images.example.invalid/picture'),
        throwsA(isA<DioException>()),
      );
      expect(adapter.requests, hasLength(3));
    },
  );

  test(
    'epoch change prevents replay even before the old tokens are cleared',
    () async {
      store.tokens = tokens('old-access', 'old-refresh');
      adapter.on('GET', '/profile', (_) {
        epoch++;
        return json(401, {'status': 401, 'code': 'unauthenticated'});
      });
      await expectLater(client.get('/profile'), throwsA(isA<ApiFailure>()));
      expect(adapter.requests, hasLength(1));
    },
  );

  test('requests already in the auth queue cannot adopt a new login', () async {
    store.tokens = tokens('old-access', 'old-refresh', ttl: Duration.zero);
    final refreshing = Completer<void>();
    final release = Completer<void>();
    final queued = Completer<void>();
    adapter.on('POST', '/auth/token/refresh', (_) async {
      refreshing.complete();
      await release.future;
      return json(200, {'data': tokensJson('rotated', 'rotated-refresh')});
    });
    client.dio.interceptors.insert(
      client.dio.interceptors.length - 1,
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path == '/queued') queued.complete();
          handler.next(options);
        },
      ),
    );
    final first = expectLater(client.get('/first'), throwsA(isA<AppFailure>()));
    await refreshing.future;
    final second = expectLater(
      client.get('/queued'),
      throwsA(isA<AppFailure>()),
    );
    await queued.future;
    epoch++;
    store.tokens = tokens('new-access', 'new-refresh', device: 'device-2');
    release.complete();
    await Future.wait([first, second]);
    expect(adapter.requests.map((options) => options.path), [
      '/auth/token/refresh',
    ]);
    expect(store.tokens?.deviceId, 'device-2');
  });

  test('an authenticated request disables automatic redirects', () async {
    store.tokens = tokens('old-access', 'old-refresh');
    adapter.on('GET', '/profile', (options) {
      expect(options.followRedirects, isFalse);
      return json(
        302,
        {},
        headers: {'location': 'https://images.example.invalid'},
      );
    });
    await expectLater(
      client.dio.get<Object?>(
        '/profile',
        options: Options(followRedirects: true),
      ),
      throwsA(isA<DioException>()),
    );
    expect(adapter.requests, hasLength(1));
  });

  for (final method in ['GET', 'POST', 'PATCH', 'DELETE']) {
    test('a delayed $method 401 cannot use a different login', () async {
      store.tokens = tokens('first-access', 'first-refresh');
      final arrived = Completer<void>();
      adapter.on(method, '/profile', (options) {
        if (!arrived.isCompleted) {
          store.tokens = tokens(
            'second-access',
            'second-refresh',
            device: 'device-2',
          );
          arrived.complete();
          return json(401, {'status': 401, 'code': 'unauthenticated'});
        }
        return json(200, {});
      });
      final request = client.dio.request<Object?>(
        '/profile',
        options: Options(method: method),
      );
      await expectLater(
        request,
        throwsA(
          isA<DioException>().having(
            (e) => e.response?.statusCode,
            'status',
            401,
          ),
        ),
      );
      expect(adapter.requests, hasLength(1));
      expect(store.tokens?.accessToken, 'second-access');
      expect(expiredCalls, 0);
    });
  }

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

    final results = await Future.wait([
      client.get('/a'),
      client.media
          .get<Map<String, dynamic>>('/b')
          .then((response) => response.data!),
    ]);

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
            store.tokens = tokens(
              'new-access',
              'new-refresh',
              device: 'device-2',
            );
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
        await expectLater(client.get('/profile'), throwsA(isA<AppFailure>()));
        expect(store.tokens?.refreshToken, 'new-refresh');
        expect(expiredCalls, 0);
        expect(adapter.requests, hasLength(1));
      },
    );
  }
}
