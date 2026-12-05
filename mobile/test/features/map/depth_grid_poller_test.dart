import 'dart:async';

import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';
import 'package:fishtactix/features/map/presentation/depth_grid_poller.dart';
import 'package:flutter_test/flutter_test.dart';

const lake = '11111111-1111-4111-8111-111111111111';
const other = '22222222-2222-4222-8222-222222222222';

DepthGrid grid(String status, [String id = lake]) =>
    DepthGrid(waterbodyId: id, status: status, tiles: const []);

/// A periodic timer driven by the test.
class _FakeTimer implements Timer {
  new(this.callback);

  final void Function(Timer) callback;
  bool cancelled = false;

  void fire() => callback(this);

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
}

void main() {
  late List<_FakeTimer> timers;
  late DateTime now;
  late List<Object> answers;
  late List<String> checked;
  late List<(String, String)> seen;
  late DepthGridPoller poller;

  Future<void> tick() async {
    timers.last.fire();
    await pumpEventQueue();
  }

  setUp(() {
    timers = [];
    now = DateTime.utc(2026, 12, 3, 12);
    answers = [];
    checked = [];
    seen = [];
    poller = DepthGridPoller(
      check: (id) async {
        checked.add(id);
        final answer = answers.removeAt(0);
        if (answer is AppFailure) throw answer;
        return answer as DepthGrid;
      },
      onGrid: (id, g) => seen.add((id, g.status)),
      periodic: (interval, callback) {
        expect(interval, const Duration(seconds: 15));
        final timer = _FakeTimer(callback);
        timers.add(timer);
        return timer;
      },
      clock: () => now,
    );
  });

  test('checks promptly until the tiles are ready', () async {
    poller.watch(lake);
    answers.addAll([grid('pending'), grid('available')]);

    await tick();
    expect(poller.watching, lake);
    await tick();

    expect(seen, [(lake, 'pending'), (lake, 'available')]);
    expect(poller.watching, isNull);
    expect(timers.single.cancelled, isTrue);
  });

  test(
    'slows checks and still follows the selected area after 20 minutes',
    () async {
      poller.watch(lake);
      answers.addAll([grid('pending'), grid('pending'), grid('available')]);
      await tick();
      now = now.add(const Duration(minutes: 20));
      await tick();
      now = now.add(const Duration(seconds: 15));
      await tick();
      expect(checked, [lake, lake]);
      expect(poller.watching, lake);
      now = now.add(const Duration(seconds: 45));
      await tick();
      expect(checked, [lake, lake, lake]);
      expect(poller.watching, isNull);
    },
  );

  test('offline checks are skipped and retried on the next tick', () async {
    poller.watch(lake);
    answers.addAll([const NetworkFailure(timeout: false), grid('unavailable')]);
    await tick();
    expect(poller.watching, lake);
    await tick();
    expect(seen, [(lake, 'unavailable')]);
    expect(poller.watching, isNull);
  });

  test(
    'deselecting or choosing another waterbody stops the old checks',
    () async {
      poller.watch(lake);
      final first = timers.single;
      poller.watch(lake);
      expect(timers, hasLength(1), reason: 'already watching');

      poller.watch(other);
      expect(first.cancelled, isTrue);
      poller.stop();
      expect(timers.last.cancelled, isTrue);
      expect(poller.watching, isNull);
      first.fire();
      await pumpEventQueue();
      expect(checked, isEmpty);
    },
  );
}
