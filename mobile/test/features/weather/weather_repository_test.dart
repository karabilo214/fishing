import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/weather/data/weather_repository.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../core/network/fake_adapter.dart';
import 'weather_fixtures.dart';

void main() {
  late AppDatabase db;
  late FakeAdapter adapter;
  late DateTime now;
  late WeatherRepository repo;
  const point = GridPoint(61, 24);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    adapter = FakeAdapter()
      ..on(
        'GET',
        '/weather/forecast',
        (_) => json(200, {'data': forecastData()}),
      )
      ..on(
        'GET',
        '/astronomy',
        (o) => json(200, {
          'data': astronomyData(o.queryParameters['date']! as String),
        }),
      );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    now = DateTime(2026, 11, 30, 15);
    repo = WeatherRepository(db, ApiClient(dio), clock: () => now);
  });

  tearDown(() => db.close());

  List<String> paths() => adapter.requests.map((r) => r.path).toList();

  test(
    'stores both facts for the grid point and serves them locally',
    () async {
      await repo.refresh(point);

      expect(paths(), ['/weather/forecast', '/astronomy']);
      expect(adapter.requests.first.queryParameters, {
        'lat': 61.0,
        'lon': 24.0,
      });
      expect(adapter.requests.last.queryParameters['date'], '2026-11-30');
      final facts = await repo.watch().first;
      expect(facts!.point, point);
      expect(facts.forecast!.current!.symbol, 'sleet');
      expect(facts.astronomy!.moonPhase, MoonPhase.waningGibbous);
      expect(facts.forecastFetchedAt, now);
    },
  );

  test('reuses fresh data and refetches only what is outdated', () async {
    await repo.refresh(point);
    now = now.add(const Duration(minutes: 20));
    await repo.refresh(point);
    expect(paths(), hasLength(2));

    now = now.add(const Duration(minutes: 11));
    await repo.refresh(point);
    expect(paths().sublist(2), ['/weather/forecast']);

    now = DateTime(2026, 12, 1, 0, 5);
    await repo.refresh(point);
    expect(paths().sublist(3), ['/weather/forecast', '/astronomy']);
  });

  test('a pull-to-refresh forces only the forecast', () async {
    await repo.refresh(point);
    await repo.refresh(point, force: true);
    expect(paths().sublist(2), ['/weather/forecast']);
  });

  test('a new place replaces both facts', () async {
    await repo.refresh(point);
    await repo.refresh(const GridPoint(60.17, 24.94));
    expect(paths().sublist(2), ['/weather/forecast', '/astronomy']);
    expect((await repo.watch().first)!.point, const GridPoint(60.17, 24.94));
  });

  test('a failed update keeps the saved copy', () async {
    await repo.refresh(point);
    adapter.routes.remove('GET /weather/forecast');
    now = now.add(const Duration(hours: 1));

    await expectLater(repo.refresh(point), throwsA(isA<NetworkFailure>()));
    final facts = await repo.watch().first;
    expect(facts!.forecast, isNotNull);
    expect(facts.forecastFetchedAt, DateTime(2026, 11, 30, 15));
  });

  test('sign-out clears the location-bound copy', () async {
    await repo.refresh(point);
    await db.clearAll();
    expect(await repo.watch().first, isNull);
  });
}
