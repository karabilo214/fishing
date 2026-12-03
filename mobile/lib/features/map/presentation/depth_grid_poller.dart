import 'dart:async';

import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';

/// Re-checks a pending on-demand depth grid while its waterbody stays
/// selected: every [interval], for at most [limit], one check at a time.
/// Stops when the grid is no longer pending, on [stop] (deselect, dispose)
/// or when another waterbody is watched. Offline checks are skipped quietly.
class DepthGridPoller {
  new({
    required this.check,
    required this.onGrid,
    this.interval = const Duration(seconds: 60),
    this.limit = const Duration(minutes: 20),
    Timer Function(Duration, void Function(Timer))? periodic,
    DateTime Function()? clock,
  }) : _periodic = periodic ?? Timer.periodic,
       _clock = clock ?? DateTime.now;

  /// Fetches the current grid (the repository's refresh).
  final Future<DepthGrid?> Function(String waterbodyId) check;

  /// Called with every answer for the watched waterbody.
  final void Function(String waterbodyId, DepthGrid grid) onGrid;
  final Duration interval;
  final Duration limit;
  final Timer Function(Duration, void Function(Timer)) _periodic;
  final DateTime Function() _clock;

  Timer? _timer;
  String? _watched;
  late DateTime _startedAt;
  bool _checking = false;

  /// The waterbody being re-checked, or null.
  String? get watching => _timer == null ? null : _watched;

  void watch(String waterbodyId) {
    if (watching == waterbodyId) return;
    stop();
    _watched = waterbodyId;
    _startedAt = _clock();
    _timer = _periodic(interval, (_) => unawaited(_tick(waterbodyId)));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _watched = null;
  }

  Future<void> _tick(String waterbodyId) async {
    if (_watched != waterbodyId || _checking) return;
    if (_clock().difference(_startedAt) >= limit) {
      stop();
      return;
    }
    _checking = true;
    try {
      final grid = await check(waterbodyId);
      if (_watched != waterbodyId || grid == null) return;
      if (!grid.isPending) stop();
      onGrid(waterbodyId, grid);
    } on AppFailure {
      // Offline for now: the next tick tries again.
    } finally {
      _checking = false;
    }
  }
}
