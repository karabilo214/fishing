import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/trips/data/local_trip_store.dart';
import 'package:fishtactix/features/trips/data/trip_preview_repository.dart';
import 'package:fishtactix/features/trips/data/trips_repository.dart';
import 'package:fishtactix/features/trips/domain/trip_draft.dart';
import 'package:fishtactix/features/trips/domain/trip_values.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> response() => {
  'schema_version': 'trip-preview/v1',
  'road': {
    'status': 'unavailable',
    'duration_seconds': null,
    'distance_m': null,
  },
  'arrival': {
    'status': 'unavailable',
    'basis': null,
    'earliest_at': null,
    'latest_exclusive_at': null,
    'destination_local_start_date': null,
    'destination_local_end_exclusive_date': null,
    'reason': 'missing_timezone',
  },
  'stay_forecast': {'status': 'unavailable', 'window': null},
  'after_arrival_forecast': {
    'status': 'unavailable',
    'window': null,
    'uncertain_until_at': null,
  },
};

void main() {
  late AppDatabase db;
  late LocalTripStore store;
  late TripPreviewRepository repository;
  late Dio dio;
  late TripDraft draft;
  late Future<Map<String, Object?>> Function(RequestOptions) answer;
  final now = DateTime.utc(2026, 12, 2);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    store = LocalTripStore(db, isOwner: (owner) => owner == 'guest');
    await db
        .into(db.syncState)
        .insert(SyncStateCompanion.insert(key: 'guest_mode', value: '1'));
    dio = Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'));
    answer = (_) async => response();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) async {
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
    repository = TripPreviewRepository(store, ApiClient(dio));
    draft = TripDraft(
      id: '00000000-0000-4000-8000-000000000001',
      ownerId: 'guest',
      createdAt: now,
      updatedAt: now,
      departureDate: TripLocalDate(2026, 12, 3),
    );
    await TripsRepository(store).save(draft);
  });
  tearDown(() async {
    dio.close(force: true);
    await db.close();
  });

  test(
    'explicit refresh writes a validated response for offline reads only',
    () async {
      expect(await repository.watch(draft).first, isNull);
      answer = (request) async {
        expect(request.path, '/trips/preview');
        expect(
          (request.data as Map<String, Object?>)['departure_date'],
          '2026-12-03',
        );
        expect(request.path, isNot(contains('ai')));
        return response();
      };
      await repository.refresh(draft);
      expect(await repository.watch(draft).first, isNotNull);
      final saved = await db.select(db.tripFactSnapshots).getSingle();
      expect(jsonDecode(saved.payload), response());
      expect(await db.select(db.weatherSnapshots).get(), isEmpty);
    },
  );

  test('malformed preview cannot overwrite an existing observation', () async {
    await repository.refresh(draft);
    final original =
        (await db.select(db.tripFactSnapshots).getSingle()).payload;
    answer = (_) async => {'schema_version': 'unsupported'};
    await expectLater(repository.refresh(draft), throwsA(isA<ApiFailure>()));
    expect(
      (await db.select(db.tripFactSnapshots).getSingle()).payload,
      original,
    );
  });

  test(
    'pending response cannot write after edit or same-owner re-entry',
    () async {
      final pending = Completer<Map<String, Object?>>();
      answer = (_) => pending.future;
      final refresh = repository.refresh(draft);
      await Future<void>.delayed(Duration.zero);
      store.invalidateSession();
      await TripsRepository(store).save(
        draft.copyWith(
          plannedTravelSeconds: 86400,
          updatedAt: now.add(const Duration(seconds: 1)),
        ),
      );
      pending.complete(response());
      await refresh;
      expect(await db.select(db.tripFactSnapshots).get(), isEmpty);
    },
  );
}
