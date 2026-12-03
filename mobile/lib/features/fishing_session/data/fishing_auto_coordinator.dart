import 'dart:async';

import 'package:fishtactix/features/fishing_session/data/fishing_auto_completion_repository.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_foreground_positions.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:fishtactix/features/media/domain/media_contracts.dart';
import 'package:fishtactix/features/weather/data/location_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

abstract interface class FishingMonotonicClock {
  Duration get elapsed;
  void stop();
}

class StopwatchFishingClock implements FishingMonotonicClock {
  final Stopwatch _watch = Stopwatch()..start();
  @override
  Duration get elapsed => _watch.elapsed;
  @override
  void stop() => _watch.stop();
}

typedef FishingAutoTimerFactory = Timer Function(Duration, void Function());
final fishingMonotonicFactoryProvider =
    Provider<FishingMonotonicClock Function()>(
      (ref) => StopwatchFishingClock.new,
    );
final fishingAutoTimerFactoryProvider = Provider<FishingAutoTimerFactory>(
  (ref) => Timer.new,
);

/// Platform observation is opt-in at real app composition, not test scaffolds.
final fishingAutoRuntimeEnabledProvider = Provider<bool>((ref) => false);

class FishingAutoUiState {
  const new({
    this.owner,
    this.sessionId,
    this.phase = 'idle',
    this.reason,
    this.candidateAt,
  });
  final String? owner;
  final String? sessionId;
  final String? reason;
  final String phase;
  final DateTime? candidateAt;
}

class _SensorRun {
  const new(this.owner, this.sessionId, this.id, this.clock, this.epoch);
  final String owner;
  final String sessionId;
  final String id;
  final FishingMonotonicClock clock;
  final int epoch;
}

class FishingAutoCoordinator {
  new(this.ref) {
    if (!ref.read(fishingAutoRuntimeEnabledProvider)) return;
    runtimeEnabled = true;
    ref.listen(
      mediaOwnerContextProvider,
      (_, next) => _owner(next),
      fireImmediately: true,
    );
  }
  final Ref ref;
  bool runtimeEnabled = false;
  bool _closed = false;
  bool _resumed = false;
  MediaOwnerContext _access = const MediaOwnerContext.none();
  FishingSession? _session;
  bool? _enabled;
  StreamSubscription<FishingSession?>? _sessions;
  StreamSubscription<bool>? _settings;
  StreamSubscription<AutoFishingFix>? _positions;
  Timer? _deadline;
  int _token = 0;
  int? _starting;
  _SensorRun? _run;
  _SensorRun? _pendingRun;
  Duration? _lastReceived;
  FishingAutoCompletionRepository? _repository;
  Future<void> _fixTail = Future.value();
  final _states = StreamController<FishingAutoUiState>.broadcast(sync: true);
  FishingAutoUiState _state = const FishingAutoUiState();
  Stream<FishingAutoUiState> watch() => Stream.multi((output) {
    output.add(_state);
    final subscription = _states.stream.listen(
      output.add,
      onDone: output.close,
    );
    output.onCancel = subscription.cancel;
  });
  FishingAutoCompletionRepository get repo {
    final current = _repository;
    if (current != null) return current;
    final created = ref.read(fishingAutoCompletionRepositoryProvider);
    _repository = created;
    return created;
  }

  bool _sameScope() =>
      !_closed &&
      ref.mounted &&
      ref.read(mediaOwnerContextProvider).ownerId == _access.ownerId &&
      ref.read(mediaOwnerContextProvider).sessionEpoch == _access.sessionEpoch;
  bool _desired() =>
      runtimeEnabled &&
      _sameScope() &&
      _resumed &&
      _enabled == true &&
      _session?.status == 'active';
  bool _current(int token) => _desired() && token == _token;

  void _publish(
    String phase, {
    String? reason,
    DateTime? candidate,
    String? sessionId,
  }) {
    if (_closed) return;
    _state = FishingAutoUiState(
      owner: _access.ownerId,
      sessionId: sessionId ?? _session?.id,
      phase: phase,
      reason: reason,
      candidateAt: candidate,
    );
    _states.add(_state);
  }

  void _owner(MediaOwnerContext access) {
    if (_access.ownerId == access.ownerId &&
        _access.sessionEpoch == access.sessionEpoch) {
      return;
    }
    _stop('owner_changed');
    unawaited(_sessions?.cancel());
    unawaited(_settings?.cancel());
    _sessions = null;
    _settings = null;
    _session = null;
    _enabled = null;
    _access = access;
    _publish('idle');
    final owner = access.ownerId;
    if (owner == null) return;
    final epoch = access.sessionEpoch;
    _sessions = ref
        .read(fishingSessionRepositoryProvider)
        .watchActive(owner)
        .listen(
          (session) {
            if (!_sameScope() || _access.sessionEpoch != epoch) return;
            final changed = _session?.id != session?.id;
            if (changed) _stop('session_changed');
            _session = session;
            unawaited(_ensureSource());
          },
          onError: (Object _) {
            if (!_sameScope() || _access.sessionEpoch != epoch) return;
            _stop('session_unavailable');
            _publish('unavailable', reason: 'session_inactive');
          },
        );
    _settings = repo
        .watchEnabled(owner)
        .listen(
          (enabled) {
            if (!_sameScope() || _access.sessionEpoch != epoch) return;
            if (_enabled != enabled) _stop('setting_changed');
            _enabled = enabled;
            if (!enabled) {
              _publish('off');
            } else {
              unawaited(_ensureSource());
            }
          },
          onError: (Object _) {
            if (!_sameScope() || _access.sessionEpoch != epoch) return;
            _stop('settings_unavailable');
            _publish('unavailable', reason: 'observation_unavailable');
          },
        );
  }

  Future<void> resume() async {
    if (_closed || !runtimeEnabled) return;
    _resumed = true;
    await _ensureSource();
  }

  void pause() {
    _resumed = false;
    _stop('background');
    _publish('paused');
  }

  Future<void> retry() async {
    if (!_desired()) return;
    _stop('retry');
    await _ensureSource();
  }

  void _haltRun(String reason) {
    final runs = {?_run, ?_pendingRun};
    _run = null;
    _pendingRun = null;
    _lastReceived = null;
    for (final run in runs) {
      run.clock.stop();
      // reset invalidates the engine's RAM receipt synchronously before await.
      unawaited(
        repo.reset(run.owner, run.id, reason: reason).catchError((Object _) {}),
      );
    }
  }

  void _stop(String reason) {
    _token++;
    _deadline?.cancel();
    _deadline = null;
    unawaited(_positions?.cancel());
    _positions = null;
    _haltRun(reason);
  }

  Future<_SensorRun?> _beginRun(int token) async {
    if (!_current(token)) return null;
    final run = _SensorRun(
      _access.ownerId!,
      _session!.id,
      const Uuid().v4(),
      ref.read(fishingMonotonicFactoryProvider)(),
      _access.sessionEpoch,
    );
    _pendingRun = run;
    final started = await repo.startRun(run.owner, run.id);
    if (!started || !_current(token) || !identical(_pendingRun, run)) {
      run.clock.stop();
      unawaited(repo.reset(run.owner, run.id).catchError((Object _) {}));
      return null;
    }
    _pendingRun = null;
    _run = run;
    return run;
  }

  Future<void> _ensureSource() async {
    if (!_desired()) {
      if (_positions != null || _run != null || _pendingRun != null) {
        _stop('inactive');
      }
      if (_enabled == false) {
        _publish('off');
      } else if (_session == null) {
        _publish('idle');
      }
      return;
    }
    if (_positions != null || _starting == _token) return;
    final token = _token;
    _starting = token;
    try {
      final reason = await repo.unavailableReason(
        _access.ownerId!,
        _session!.id,
      );
      if (!_current(token)) return;
      if (reason != null) {
        _publish('unavailable', reason: reason);
        return;
      }
      final source = ref.read(fishingForegroundPositionsProvider);
      final access = await source.access();
      if (!_current(token)) return;
      if (access != LocationAccess.granted) {
        _publish('unavailable', reason: 'gps_unavailable');
        return;
      }
      if (await _beginRun(token) == null) return;
      if (!_current(token)) return;
      _publish('checking');
      _armDeadline(token);
      _positions = source.watch().listen(
        (fix) => _onFix(fix, token),
        onError: (Object _) {
          if (_current(token)) {
            _stop('position_error');
            _publish('unavailable', reason: 'gps_unavailable');
          }
        },
        onDone: () {
          if (_current(token)) {
            _stop('position_ended');
            _publish('unavailable', reason: 'gps_unavailable');
          }
        },
        cancelOnError: true,
      );
    } on Object {
      if (_current(token)) {
        _stop('observation_error');
        _publish('unavailable', reason: 'observation_unavailable');
      }
    } finally {
      if (_starting == token) _starting = null;
      if (token != _token && _desired() && _positions == null) {
        unawaited(_ensureSource());
      }
    }
  }

  void _armDeadline(int token) {
    _deadline?.cancel();
    _deadline = ref.read(fishingAutoTimerFactoryProvider)(
      FishingAutoCompletionRepository.fixDeadline,
      () {
        if (!_current(token)) return;
        _haltRun('position_missing');
        _publish('unavailable', reason: 'gps_unavailable');
      },
    );
  }

  void _onFix(AutoFishingFix fix, int token) {
    if (!_current(token)) return;
    final run = _run;
    if (run != null &&
        _lastReceived != null &&
        run.clock.elapsed - _lastReceived! >=
            FishingAutoCompletionRepository.fixDeadline) {
      _haltRun('position_gap');
    }
    final receivedRun = _run;
    final receivedElapsed = receivedRun?.clock.elapsed;
    _lastReceived = receivedElapsed;
    _armDeadline(token);
    final next = _fixTail.then(
      (_) => _accept(fix, token, receivedRun, receivedElapsed),
    );
    _fixTail = next.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {
        if (_current(token)) {
          _haltRun('observation_error');
          _publish('unavailable', reason: 'observation_unavailable');
        }
      },
    );
  }

  Future<void> _accept(
    AutoFishingFix fix,
    int token,
    _SensorRun? receivedRun,
    Duration? receivedElapsed,
  ) async {
    if (!_current(token)) return;
    // A queued receipt belongs to its sensor run, never to a later restart.
    if (receivedRun != null && !identical(_run, receivedRun) ||
        receivedRun == null && _run != null) {
      return;
    }
    final run = receivedRun ?? await _beginRun(token);
    if (run == null || !_current(token) || !identical(_run, run)) return;
    if (receivedRun == null) _lastReceived = Duration.zero;
    final observation = await repo.observe(
      run.owner,
      run.sessionId,
      runId: run.id,
      fix: fix,
      // SQL/queue latency is not elapsed observation time.
      monotonicElapsed: receivedElapsed ?? Duration.zero,
    );
    if (observation.status == FishingAutoStatus.completed) {
      if (_sameScope() &&
          _access.ownerId == run.owner &&
          _access.sessionEpoch == run.epoch &&
          (_session == null || _session?.id == run.sessionId)) {
        _stop('completed');
        _publish('completed', sessionId: run.sessionId);
      }
      return;
    }
    if (!_current(token) || !identical(_run, run)) return;
    switch (observation.status) {
      case FishingAutoStatus.inside:
        _publish('inside');
      case FishingAutoStatus.waiting:
        _publish('waiting', candidate: observation.candidateAt);
      case FishingAutoStatus.completed:
        _stop('completed');
        _publish('completed');
      case FishingAutoStatus.unavailable:
        _haltRun('invalid_observation');
        if (observation.reason == 'boundary_unavailable' ||
            observation.reason == 'disabled' ||
            observation.reason == 'session_inactive' ||
            observation.reason == 'observation_unavailable') {
          _stop('unavailable');
        }
        _publish('unavailable', reason: observation.reason);
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    _stop('disposed');
    unawaited(_sessions?.cancel());
    unawaited(_settings?.cancel());
    unawaited(_states.close());
  }
}

final fishingAutoCoordinatorProvider = Provider<FishingAutoCoordinator>((ref) {
  final coordinator = FishingAutoCoordinator(ref);
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
final fishingAutoUiProvider = StreamProvider<FishingAutoUiState>(
  (ref) => ref.watch(fishingAutoCoordinatorProvider).watch(),
);
