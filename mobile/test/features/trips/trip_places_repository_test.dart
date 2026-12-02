import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:fishtactix/features/trips/data/trip_places_repository.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> place(String selection) => {
  'point': {'latitude': 52.5, 'longitude': 13.4},
  'label': 'Berlin',
  'timezone_id': 'Europe/Berlin',
  'source_id': 'geoapify-geocoding-v1',
  'source_record_id': 'source-place',
  'attribution': 'Powered by Geoapify; OpenStreetMap',
  'selection': selection,
};
void main() {
  late AppDatabase db;
  late LocalTripStore store;
  late TripPlacesRepository repo;
  late TripDraft draft;
  late Dio dio;
  late Future<Map<String, Object?>> Function(RequestOptions) answer;
  late List<RequestOptions> requests;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalTripStore(db, isOwner: (id) => id == 'guest');
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    draft = TripDraft(
      id: '00000000-0000-4000-8000-000000000001',
      ownerId: 'guest',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );
    await TripsRepository(store).save(draft);
    dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
    requests = [];
    answer = (_) async => {
      'places': [place('search')],
    };
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
          requests.add(request);
          handler.resolve(
            Response<Map<String, Object?>>(
              requestOptions: request,
              statusCode: 200,
              data: {'data': await answer(request)},
            ),
          );
        },
      ),
    );
    repo = TripPlacesRepository(store, ApiClient(dio));
  });
  tearDown(() async {
    dio.close(force: true);
    await db.close();
  });

  test(
    'watching search is offline; submit stores results and attribution',
    () async {
      expect(await repo.watchSearch(draft, 'Berlin', 'en').first, isNull);
      expect(requests, isEmpty);
      await repo.search(draft, '  Berlin  ', 'en');
      expect(requests.single.path, '/trips/places/search');
      expect(requests.single.data, {'text': 'Berlin', 'language': 'en'});
      final result = await repo.watchSearch(draft, 'Berlin', 'en').first;
      expect(result!.places.single.timezoneId, 'Europe/Berlin');
      expect(result.places.single.attribution, contains('Geoapify'));
      expect(await repo.watchSearch(draft, 'Berlin', 'de').first, isNull);
      expect(await db.select(db.weatherSnapshots).get(), isEmpty);
    },
  );
  test(
    'map resolution reads its persisted exact point and permits unknown zone',
    () async {
      answer = (_) async => {
        'places': [
          {...place('map'), 'timezone_id': null},
        ],
      };
      final result = await repo.resolveMapPoint(
        draft,
        TripGeoPoint(52.5, 13.4),
        'en',
      );
      expect(result!.point, TripGeoPoint(52.5, 13.4));
      expect(result.timezoneId, isNull);
      expect((await db.select(db.tripFactSnapshots).get()).length, 1);
    },
  );
  test('a nearest address cannot silently move the map selection', () async {
    answer = (_) async => {
      'places': [place('map')],
    };
    await expectLater(
      repo.resolveMapPoint(draft, TripGeoPoint(52.51, 13.41), 'en'),
      throwsA(isA<ApiFailure>()),
    );
    expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
  });
  test(
    'response after same-owner re-entry cannot repopulate source data',
    () async {
      final pending = Completer<Map<String, Object?>>();
      final started = Completer<void>();
      answer = (_) {
        started.complete();
        return pending.future;
      };
      final request = repo.search(draft, 'Berlin', 'en');
      await started.future;
      store.invalidateSession();
      pending.complete({
        'places': [place('search')],
      });
      await request;
      expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
    },
  );
}
