import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_location_context.dart';
import 'package:fishtactix/features/map/data/depth_grid_repository.dart';
import 'package:fishtactix/features/map/domain/depth_area.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:flutter_test/flutter_test.dart';

String u16(List<int> values) {
  final data = ByteData(values.length * 2);
  for (var i = 0; i < values.length; i++) {
    data.setUint16(i * 2, values[i], Endian.little);
  }
  return base64Encode(zlib.encode(data.buffer.asUint8List()));
}

/// The same 3×2 tile the backend test serves (row-major from north-west).
Map<String, Object?> gridJson({String status = 'available'}) => {
  'waterbody_id': '11111111-1111-4111-8111-111111111111',
  'status': status,
  'not_for_navigation': true,
  'attribution': 'Contains modified Copernicus Sentinel data 2024',
  'latest_image_date': '2024-09-20',
  'tiles': [
    {
      'origin_lon': 24.001,
      'origin_lat': 61.002,
      'cell_lon': 0.0001,
      'cell_lat': 0.0001,
      'width': 3,
      'height': 2,
      'depth_min_cm': u16([50, 100, 400, 65535, 200, 0]),
      'depth_max_cm': u16([100, 150, 65534, 65535, 300, 50]),
      'quality': base64Encode(zlib.encode([80, 70, 60, 0, 50, 90])),
    },
  ],
};

class _FakeApi implements ApiClient {
  new(this.answer);

  Map<String, Object?>? answer;
  int calls = 0;
  final List<String> posts = [];
  final List<Object?> postBodies = [];
  Map<String, Object?> Function(Object?)? tileResponse;

  /// Null makes POST fail like a lost network.
  String? postStatus = 'pending';

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, Object?>? query,
    String? accountId,
  }) async {
    calls++;
    final data = answer;
    if (data == null) {
      throw const NetworkFailure(timeout: false);
    }
    return {'data': data};
  }

  @override
  Future<Map<String, dynamic>> post(
    String path, {
    Object? data,
    String? idempotencyKey,
    String? accountId,
  }) async {
    final status = postStatus;
    if (status == null) {
      throw const NetworkFailure(timeout: false);
    }
    posts.add(path);
    postBodies.add(data);
    if (tileResponse case final respond?) return {'data': respond(data)};
    return {
      'data': {'status': status},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, Object?> statusJson(String status) => {
  'waterbody_id': '11111111-1111-4111-8111-111111111111',
  'status': status,
  'tiles': <Object?>[],
};

void main() {
  test('depth summary keeps covered bands and open ranges only', () {
    final json = gridJson();
    final tile = DepthGridTile.fromJson(
      (json['tiles']! as List<Object?>).single! as Map<String, Object?>,
    );
    final area = DepthArea.around(
      json['waterbody_id']! as String,
      61.002,
      24.001,
    )!;
    final bands = summarizeFishingDepths([tile], area);
    expect(bands, hasLength(2));
    expect(bands.first.toJson(), {
      'from_m': 0,
      'to_m': 20,
      'min_m': 0.5,
      'max_m': null,
      'cells': 4,
    });
    expect(bands.last.toJson(), {
      'from_m': 20,
      'to_m': 40,
      'min_m': 0,
      'max_m': 0.5,
      'cells': 1,
    });
    expect(summarizeFishingDepths(const [], area), isEmpty);
  });

  test('public cells cover the same radius on either side of the dateline', () {
    const id = '11111111-1111-4111-8111-111111111111';
    final area = DepthArea.around(id, 61, 179.998)!;
    expect(area.contains(61, -179.998), isTrue);
    expect(area.contains(61, -179.98), isFalse);
    expect(area.tileKeys.length, lessThanOrEqualTo(12));
    expect(
      area.tileKeys.map(DepthArea.bounds).any((b) => b.west == -180),
      isTrue,
    );
    expect(
      area.tileKeys.map(DepthArea.bounds).any((b) => b.east > 179.99),
      isTrue,
    );
    expect(
      DepthArea.around(id, 89.999, 180)!.tileKeys.length,
      lessThanOrEqualTo(12),
    );
  });

  test(
    'refreshes legacy relief in the background and saves its new revision',
    () async {
      final dir = await Directory.systemTemp.createTemp('relief-grid-');
      addTearDown(() => dir.delete(recursive: true));
      final legacy = gridJson()..['relief_current'] = false;
      final api = _FakeApi(legacy);
      final repo = DepthGridRepository(api, directory: () async => dir);
      final id = legacy['waterbody_id']! as String;
      final pending = (await repo.refresh(id))!;
      expect(pending.hasCells, isTrue);
      expect(pending.isPending, isTrue);
      expect(api.posts, hasLength(1));
      expect((await repo.saved(id))!.hasCells, isTrue);

      api.answer = gridJson()
        ..['relief_current'] = true
        ..['profile_relief'] = {
          'revision': 'a' * 64,
          'features': [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [24.001, 61.001],
              },
              'properties': {'kind': 'slope_break_candidate'},
            },
          ],
        };
      final fresh = (await repo.refresh(id))!;
      expect(fresh.isPending, isFalse);
      expect(fresh.profileRelief!.hasFeatures, isTrue);
      api.answer = null;
      expect(
        (await repo.saved(id))!.profileRelief!.key,
        fresh.profileRelief!.key,
      );
      expect(api.posts, hasLength(1));
    },
  );
  test('decodes ranges, deeper-than and no-data cells', () {
    final grid = DepthGrid.fromJson(gridJson());

    final shallow = grid.at(61.00195, 24.00105)!;
    expect(shallow.minM, 0.5);
    expect(shallow.maxM, 1.0);
    expect(shallow.quality, 80);

    final deep = grid.at(61.00195, 24.00125)!;
    expect(deep.deeperThan, isTrue);
    expect(deep.minM, 4.0);

    expect(grid.at(61.00185, 24.00105), isNull, reason: 'no data');
    expect(grid.at(61.5, 24.5), isNull, reason: 'outside the grid');
    expect(grid.hasCells, isTrue);
  });

  test('merges a row of one depth class into one rectangle', () {
    final features =
        DepthGrid.fromJson(gridJson()).toGeoJson()['features']!
            as List<Object?>;

    // Row 1: 0.5–1 m (class 0), 1–1.5 m (class 1), deeper than 4 m (class 3);
    // row 2: no data, 2–3 m (class 2), 0–0.5 m (class 0).
    expect(features, hasLength(5));
    final props = [
      for (final f in features.cast<Map<String, Object?>>())
        f['properties']! as Map<String, Object?>,
    ];
    expect(props.map((p) => p['depth_min_m']), [0.0, 1.0, 3.0, 2.0, 0.0]);
    expect(props[2]['deeper_than'], isTrue);
  });

  test('a waterbody without a grid has no cells', () {
    final grid = DepthGrid.fromJson({
      ...gridJson(status: 'no_data'),
      'tiles': [],
    });
    expect(grid.hasCells, isFalse);
    expect(grid.toGeoJson()['features'], isEmpty);
  });

  test('rejects a tile whose arrays do not match its size', () {
    final json = gridJson();
    ((json['tiles']! as List<Object?>).first!
        as Map<String, Object?>)['quality'] = base64Encode([
      1,
      2,
    ]);
    expect(() => DepthGrid.fromJson(json), throwsFormatException);
  });

  group('repository', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('depth-grids'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('keeps the downloaded grid for offline use', () async {
      final api = _FakeApi(gridJson());
      final repo = DepthGridRepository(api, directory: () async => dir);
      const id = '11111111-1111-4111-8111-111111111111';

      expect(await repo.saved(id), isNull);
      expect((await repo.refresh(id))!.hasCells, isTrue);

      api.answer = null;
      await expectLater(repo.refresh(id), throwsA(isA<AppFailure>()));
      final offline = await repo.saved(id);
      expect(offline!.at(61.00195, 24.00105)!.minM, 0.5);
    });

    test('a grid not computed yet is requested once and is pending', () async {
      final api = _FakeApi(statusJson('not_computed'));
      final repo = DepthGridRepository(api, directory: () async => dir);
      const id = '11111111-1111-4111-8111-111111111111';

      final first = await repo.refresh(id);
      expect(first!.isPending, isTrue);
      expect(api.posts, ['/waterbodies/$id/depth-grid/request']);

      final again = await repo.refresh(id);
      expect(again!.isPending, isTrue, reason: 'queued in this session');
      expect(api.posts, hasLength(1), reason: 'once per waterbody');
      expect(await repo.saved(id), isNull, reason: 'nothing to keep yet');
    });

    test('a saved grid is not replaced by a pending answer', () async {
      final api = _FakeApi(gridJson());
      final repo = DepthGridRepository(api, directory: () async => dir);
      const id = '11111111-1111-4111-8111-111111111111';
      await repo.refresh(id);

      api.answer = statusJson('pending');
      expect((await repo.refresh(id))!.isPending, isTrue);
      api.answer = statusJson('not_computed');
      expect((await repo.refresh(id))!.isPending, isTrue);
      expect((await repo.saved(id))!.hasCells, isTrue);
    });

    test(
      'unavailable keeps nothing new; a disabled provider drops the copy',
      () async {
        final api = _FakeApi(gridJson());
        final repo = DepthGridRepository(api, directory: () async => dir);
        const id = '11111111-1111-4111-8111-111111111111';
        await repo.refresh(id);

        api.answer = statusJson('unavailable');
        expect((await repo.refresh(id))!.hasCells, isFalse);
        expect(api.posts, isEmpty);

        api.answer = statusJson('provider_disabled');
        await repo.refresh(id);
        expect(await repo.saved(id), isNull);
      },
    );

    test('a quiet request survives being offline and is retried', () async {
      final api = _FakeApi(statusJson('not_computed'))..postStatus = null;
      final repo = DepthGridRepository(api, directory: () async => dir);
      const id = '11111111-1111-4111-8111-111111111111';

      await repo.requestQuietly(id);
      expect(api.posts, isEmpty);

      api.postStatus = 'pending';
      await repo.requestQuietly(id);
      await repo.requestQuietly(id);
      expect(api.posts, hasLength(1));
      await repo.requestQuietly('../escape');
      expect(api.posts, hasLength(1));
    });

    test(
      'shows model fallback, then saves fused public tiles for offline use',
      () async {
        const id = '11111111-1111-4111-8111-111111111111';
        final area = DepthArea.around(id, 61.00195, 24.00105)!;
        final api = _FakeApi(null);
        var model = true;
        var damaged = false;
        api.tileResponse = (_) => {
          'waterbody_id': id,
          'fused_enabled': true,
          'model_enabled': true,
          'tiles': [
            for (final key in area.tileKeys)
              {
                'key': key,
                'status': key == '15100.9888'
                    ? (model ? 'pending' : 'available')
                    : 'outside_waterbody',
                'modelled': model && key == '15100.9888',
                'grid': key == '15100.9888'
                    ? (damaged ? statusJson('available') : gridJson())
                    : null,
              },
          ],
        };
        final repo = DepthGridRepository(api, directory: () async => dir);
        final provisional = (await repo.refreshArea(area))!;
        expect(provisional.isPending, isTrue);
        expect(provisional.hasModelFallback, isTrue);
        expect(provisional.at(61.00195, 24.00105)?.minM, .5);
        expect(await repo.savedArea(area, forCasting: true), isNull);
        expect(api.posts.single, '/waterbodies/$id/depth-grid/tiles');
        expect(api.postBodies.single, {'tiles': area.tileKeys});
        expect(jsonEncode(api.postBodies), isNot(contains('61.00195')));
        model = false;
        final ready = (await repo.refreshArea(area, forCasting: true))!;
        expect(ready.isPending, isFalse);
        expect(ready.hasCells, isTrue);
        expect(api.calls, 0);
        damaged = true;
        final damagedRefresh = (await repo.refreshArea(area))!;
        expect(damagedRefresh.hasCells, isTrue);
        expect(damagedRefresh.isPending, isTrue);
        expect(dir.listSync().single.path, contains('15100.9888.json'));

        final offline = DepthGridRepository(
          _FakeApi(null),
          directory: () async => dir,
        );
        final nearby = DepthArea.around(id, 61.002, 24.002)!;
        expect(
          (await offline.savedArea(nearby, forCasting: true))?.hasCells,
          isTrue,
        );
        final far = DepthArea.around(id, 61.0099, 24.002)!;
        expect(await offline.savedArea(far), isNull);
      },
    );

    test(
      'keeps a partial fused grid visible while another tile is pending',
      () async {
        const id = '11111111-1111-4111-8111-111111111111';
        final area = DepthArea.around(id, 61.00195, 24.00105)!;
        final api = _FakeApi(null)
          ..tileResponse = (_) => {
            'waterbody_id': id,
            'fused_enabled': true,
            'model_enabled': true,
            'tiles': [
              for (final key in area.tileKeys)
                {
                  'key': key,
                  'status': key == '15100.9888' ? 'available' : 'pending',
                  'modelled': false,
                  'grid': key == '15100.9888' ? gridJson() : null,
                },
            ],
          };
        final repo = DepthGridRepository(api, directory: () async => dir);
        final grid = (await repo.refreshArea(area, forCasting: true))!;
        expect(grid.hasCells, isTrue);
        expect(grid.isPending, isTrue);
        expect(grid.at(61.00195, 24.00105)?.minM, .5);
      },
    );

    test(
      'renders a downloaded grid when the cache byte limit prevents a write',
      () async {
        const id = '11111111-1111-4111-8111-111111111111';
        final area = DepthArea.around(id, 61.00195, 24.00105)!;
        final api = _FakeApi(null)
          ..tileResponse = (_) => {
            'waterbody_id': id,
            'fused_enabled': true,
            'model_enabled': true,
            'tiles': [
              for (final key in area.tileKeys)
                {
                  'key': key,
                  'status': key == '15100.9888'
                      ? 'available'
                      : 'outside_waterbody',
                  'modelled': false,
                  'grid': key == '15100.9888' ? gridJson() : null,
                },
            ],
          };
        final repo = DepthGridRepository(
          api,
          directory: () async => dir,
          cacheBytes: 10,
        );
        expect((await repo.refreshArea(area))?.hasCells, isTrue);
        expect(dir.listSync(), isEmpty);
        expect(await repo.savedArea(area), isNull);
      },
    );

    test('ignores ids that are not UUIDs', () async {
      final repo = DepthGridRepository(
        _FakeApi(gridJson()),
        directory: () async => dir,
      );
      expect(await repo.refresh('../escape'), isNull);
      expect(dir.listSync(), isEmpty);
    });
  });
}
