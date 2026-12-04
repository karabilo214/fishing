import 'dart:async';

import 'package:fishtactix/features/relief/domain/relief_map_view.dart';
import 'package:fishtactix/features/relief/presentation/relief_map_layer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'relief_fixtures.dart';
import 'relief_survey_fixtures.dart';

class Surface implements ReliefMapSurface {
  final calls = <String>[];
  Map<String, Object?>? data;
  Completer<void>? waitForSource;
  bool fail = false;
  @override
  Future<void> clear() async {
    calls.add('clear');
    data = null;
  }

  @override
  Future<void> source(Map<String, Object?> collection) async {
    calls.add('source');
    data = collection;
    if (waitForSource case final gate?) {
      await gate.future;
    }
  }

  @override
  Future<void> fills(ReliefMapStyle style) async {
    calls.add('fills');
    if (fail) throw StateError('Style unavailable');
  }

  @override
  Future<void> halo(ReliefMapStyle style) async {
    calls.add('halo');
  }

  @override
  Future<void> boundaries(ReliefMapStyle style) async {
    calls.add('boundaries');
  }

  @override
  Future<void> deeper(ReliefMapStyle style) async {
    calls.add('deeper');
  }

  @override
  Future<void> shallower(ReliefMapStyle style) async {
    calls.add('shallower');
  }
}

void main() {
  const style = ReliefMapStyle('#ffffff', '#22b3c6', '#f59e0b', '#0f2e3a');
  late Surface surface;
  late ReliefMapLayer layer;
  late ReliefMapView view;
  setUp(() {
    surface = Surface();
    layer = ReliefMapLayer(surface);
    view = ReliefMapView.fromSnapshots(body, dataset, [
      snapshot(reliefResponse(body, dataset)),
    ]);
  });
  test('orders layers and avoids redundant updates', () async {
    await layer.update(view, style);
    expect(surface.calls, [
      'clear',
      'source',
      'fills',
      'halo',
      'boundaries',
      'deeper',
      'shallower',
    ]);
    await layer.update(view, style);
    expect(surface.calls, hasLength(7));
    await layer.update(null, style);
    expect(surface.data, isNull);
    expect(surface.calls.last, 'clear');
  });
  test('a late source cannot add contours after changing selection', () async {
    final gate = Completer<void>();
    surface.waitForSource = gate;
    final old = layer.update(view, style);
    while (!surface.calls.contains('source')) {
      await Future<void>.delayed(Duration.zero);
    }
    final next = layer.update(null, style);
    gate.complete();
    await old;
    await next;
    expect(surface.data, isNull);
    expect(surface.calls, isNot(contains('boundaries')));
  });
  test(
    'style reload and theme changes rebuild the same saved geometry',
    () async {
      await layer.update(view, style);
      layer.invalidate();
      await layer.update(view, style);
      expect(surface.calls.where((c) => c == 'source'), hasLength(2));
      await layer.update(
        view,
        const ReliefMapStyle('#000000', '#22b3c6', '#f59e0b', '#ffffff'),
      );
      expect(surface.calls.where((c) => c == 'source'), hasLength(3));
    },
  );
  test(
    'failed layer creation clears the source and a later update can recover',
    () async {
      surface.fail = true;
      await expectLater(layer.update(view, style), throwsStateError);
      surface.fail = false;
      await layer.update(view, style);
      expect(
        surface.calls.where((c) => c == 'clear').length,
        greaterThanOrEqualTo(3),
      );
      expect(surface.data, isNotNull);
      expect(surface.calls.last, 'shallower');
    },
  );
  test(
    'disposing during a native operation prevents subsequent layer creation',
    () async {
      final gate = Completer<void>();
      surface.waitForSource = gate;
      final pending = layer.update(view, style);
      while (!surface.calls.contains('source')) {
        await Future<void>.delayed(Duration.zero);
      }
      layer.dispose();
      gate.complete();
      await pending;
      expect(surface.calls, isNot(contains('boundaries')));
    },
  );
}
