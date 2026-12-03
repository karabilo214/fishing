import 'dart:async';

import 'package:drift/native.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_completion_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_foreground_positions.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const autoSessionId = '10000000-0000-4000-8000-000000000101';
final autoAccessProvider =
    NotifierProvider<AutoFixtureAccess, MediaOwnerContext>(
      AutoFixtureAccess.new,
    );

class AutoFixtureAccess extends Notifier<MediaOwnerContext> {
  @override
  MediaOwnerContext build() => const MediaOwnerContext(
    ownerId: 'guest',
    cloudAllowed: false,
    sessionEpoch: 1,
  );
  void reenter() {
    state = MediaOwnerContext(
      ownerId: state.ownerId,
      cloudAllowed: state.cloudAllowed,
      sessionEpoch: state.sessionEpoch + 1,
    );
  }
}

class AutoFixtureClock implements FishingMonotonicClock {
  @override
  Duration elapsed = Duration.zero;
  bool stopped = false;
  @override
  void stop() => stopped = true;
}

class AutoFixtureTimer implements Timer {
  new(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  @override
  bool isActive = true;
  @override
  int tick = 0;
  @override
  void cancel() => isActive = false;
  void fire() {
    if (!isActive) return;
    isActive = false;
    tick++;
    callback();
  }
}

class AutoFixturePositions implements FishingForegroundPositions {
  final fixes = StreamController<AutoFishingFix>.broadcast(sync: true);
  Completer<LocationAccess>? pendingAccess;
  int accessCalls = 0;
  int watches = 0;
  @override
  Future<LocationAccess> access() async {
    accessCalls++;
    return pendingAccess == null
        ? LocationAccess.granted
        : await pendingAccess!.future;
  }

  @override
  Stream<AutoFishingFix> watch() {
    watches++;
    return fixes.stream;
  }
}

class AutoFixtureSessions extends FishingSessionRepository {
  new(super.db) : super(isOwner: (_) => true, epoch: () => 1);
  final changes = StreamController<FishingSession?>.broadcast(sync: true);
  final initial = FishingSession(
    id: autoSessionId,
    ownerId: 'guest',
    version: 1,
    startedAt: DateTime.utc(2026, 12, 3),
    input: FishingStartInput(placeName: 'Synthetic place'),
    initialSnapshot: FishingInitialSnapshot(
      capturedAt: DateTime.utc(2026, 12, 3),
      sections: {
        for (final key in FishingInitialSnapshot.keys)
          key: FishingConditionSnapshot(
            status: 'no_data',
            reason: 'not_cached',
          ),
      },
    ),
  );
  @override
  Stream<FishingSession?> watchActive(String owner) => Stream.multi((output) {
    output.add(initial);
    final sub = changes.stream.listen(output.add);
    output.onCancel = sub.cancel;
  });
}

class AutoFixtureRepository extends FishingAutoCompletionRepository {
  new(super.db) : super(isOwner: (_) => true, epoch: () => 1);
  final settings = StreamController<bool>.broadcast(sync: true);
  final starts = <String>[];
  final resets = <String>[];
  final elapsed = <Duration>[];
  Completer<void>? firstObservation;
  Completer<void>? pendingStart;
  @override
  Stream<bool> watchEnabled(String owner) => Stream.multi((output) {
    output.add(true);
    final sub = settings.stream.listen(output.add);
    output.onCancel = sub.cancel;
  });
  @override
  Future<String?> unavailableReason(String owner, String sessionId) async =>
      null;
  @override
  Future<bool> startRun(String owner, String runId) async {
    starts.add(runId);
    await pendingStart?.future;
    return true;
  }

  @override
  Future<void> reset(
    String owner,
    String runId, {
    String reason = 'interrupted',
  }) async {
    resets.add(runId);
  }

  @override
  Future<FishingAutoObservation> observe(
    String owner,
    String sessionId, {
    required String runId,
    required AutoFishingFix fix,
    required Duration monotonicElapsed,
  }) async {
    elapsed.add(monotonicElapsed);
    if (elapsed.length == 1) await firstObservation?.future;
    return FishingAutoObservation(
      FishingAutoStatus.waiting,
      candidateAt: fix.receivedAt,
    );
  }
}

class AutoCoordinatorFixture {
  final db = AppDatabase(NativeDatabase.memory());
  final source = AutoFixturePositions();
  final clocks = <AutoFixtureClock>[];
  final timers = <AutoFixtureTimer>[];
  late final sessions = AutoFixtureSessions(db);
  late final repository = AutoFixtureRepository(db);
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      fishingAutoRuntimeEnabledProvider.overrideWithValue(true),
      mediaOwnerContextProvider.overrideWith(
        (ref) => ref.watch(autoAccessProvider),
      ),
      fishingSessionRepositoryProvider.overrideWithValue(sessions),
      fishingAutoCompletionRepositoryProvider.overrideWithValue(repository),
      fishingForegroundPositionsProvider.overrideWithValue(source),
      fishingMonotonicFactoryProvider.overrideWithValue(() {
        final clock = AutoFixtureClock();
        clocks.add(clock);
        return clock;
      }),
      fishingAutoTimerFactoryProvider.overrideWithValue((duration, callback) {
        final timer = AutoFixtureTimer(duration, callback);
        timers.add(timer);
        return timer;
      }),
    ],
  );
  late final FishingAutoCoordinator coordinator = container.read(
    fishingAutoCoordinatorProvider,
  );
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> resume() async {
    await coordinator.resume();
    await settle();
  }

  void fix(int second) {
    if (clocks.isNotEmpty && !clocks.last.stopped) {
      clocks.last.elapsed = Duration(seconds: second);
    }
    final time = DateTime.utc(2026, 12, 3).add(Duration(seconds: second));
    source.fixes.add(
      AutoFishingFix(
        latitude: 0.1,
        longitude: 0.1,
        accuracyM: 5,
        observedAt: time,
        receivedAt: time,
      ),
    );
  }

  Future<void> close() async {
    container.dispose();
    await settle();
    await source.fixes.close();
    await sessions.changes.close();
    await repository.settings.close();
    sessions.dispose();
    repository.dispose();
    await db.close();
  }
}

void main() => fishingAutoCoordinatorTests();

void fishingAutoCoordinatorTests() {
  test('queue processing latency never adds observation time', () async {
    final f = AutoCoordinatorFixture();
    addTearDown(f.close);
    f.repository.firstObservation = Completer<void>();
    await f.resume();
    f.fix(10);
    await f.settle();
    f.fix(20);
    f.clocks.last.elapsed = const Duration(seconds: 29);
    f.repository.firstObservation!.complete();
    await f.settle();
    expect(f.repository.elapsed, [
      const Duration(seconds: 10),
      const Duration(seconds: 20),
    ]);
  });

  test('a timeout discards queued old-run receipts before restart', () async {
    final f = AutoCoordinatorFixture();
    addTearDown(f.close);
    f.repository.firstObservation = Completer<void>();
    await f.resume();
    f.fix(10);
    await f.settle();
    f.fix(20);
    f.timers.last.fire();
    expect(f.timers.last.duration, FishingAutoCompletionRepository.fixDeadline);
    f.fix(80);
    f.repository.firstObservation!.complete();
    await f.settle();
    expect(f.repository.elapsed, [const Duration(seconds: 10), Duration.zero]);
    expect(f.repository.starts, hasLength(2));
    expect(f.source.watches, 1);
  });

  test('pause during sensor access cannot start a late subscription', () async {
    final f = AutoCoordinatorFixture();
    addTearDown(f.close);
    f.source.pendingAccess = Completer<LocationAccess>();
    final starting = f.resume();
    await f.settle();
    f.coordinator.pause();
    f.source.pendingAccess!.complete(LocationAccess.granted);
    await starting;
    await f.settle();
    expect(f.source.watches, 0);
    expect(f.repository.starts, isEmpty);
  });

  test('same-owner reentry and OFF cancel pending run startup', () async {
    for (final reenter in [true, false]) {
      final f = AutoCoordinatorFixture();
      f.repository.pendingStart = Completer<void>();
      await f.coordinator.resume();
      await f.settle();
      if (reenter) {
        f.container.read(autoAccessProvider.notifier).reenter();
      } else {
        f.repository.settings.add(false);
      }
      await f.settle();
      f.coordinator.pause();
      f.repository.pendingStart!.complete();
      await f.settle();
      expect(f.source.watches, 0);
      expect(f.repository.resets, contains(f.repository.starts.first));
      await f.close();
    }
  });

  test(
    'runtime disabled never constructs platform or storage dependencies',
    () async {
      final container = ProviderContainer(
        overrides: [
          fishingForegroundPositionsProvider.overrideWith(
            (_) => throw StateError('Unexpected sensor construction'),
          ),
          fishingAutoCompletionRepositoryProvider.overrideWith(
            (_) => throw StateError('Unexpected storage construction'),
          ),
        ],
      );
      final coordinator = container.read(fishingAutoCoordinatorProvider);
      await coordinator.resume();
      coordinator.pause();
      container.dispose();
    },
  );
}
