import 'dart:async';

import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/features/map/domain/depth_grid.dart';

/// Re-checks pending tiles while the area stays selected, one check at a time.
class DepthGridPoller {
  new({
    required this.check,
    required this.onGrid,
    this.interval = const Duration(seconds: 15),
    this.slowAfter = const Duration(minutes: 2),
    this.slowInterval = const Duration(minutes: 1),
    Timer Function(Duration, void Function(Timer))? periodic,
    DateTime Function()? clock,
  }) : _periodic = periodic ?? Timer.periodic,
       _clock = clock ?? DateTime.now;

  /// Fetches the current grid (the repository's refresh).
  final Future<DepthGrid?> Function(String waterbodyId) check;

  /// Called with every answer for the watched waterbody.
  final void Function(String waterbodyId, DepthGrid grid) onGrid;
  final Duration interval;
  final Duration slowAfter;
  final Duration slowInterval;
  final Timer Function(Duration, void Function(Timer)) _periodic;
  final DateTime Function() _clock;

  Timer? _timer;
  String? _watched;
  late DateTime _startedAt;
  bool _checking = false;
  int _generation = 0;
  DateTime? _lastCheck;

  /// The waterbody being re-checked, or null.
  String? get watching => _timer == null ? null : _watched;

  void watch(String waterbodyId) {
    if (watching == waterbodyId) return;
    stop();
    _watched = waterbodyId;
    _startedAt = _clock();
    _lastCheck = null;
    final generation = _generation;
    _timer = _periodic(
      interval,
      (_) => unawaited(_tick(waterbodyId, generation)),
    );
  }

  void stop() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _watched = null;
  }

  Future<void> _tick(String waterbodyId, int generation) async {
    if (_generation != generation || _checking) return;
    final now = _clock();
    final last = _lastCheck;
    if (last != null &&
        now.difference(_startedAt) >= slowAfter &&
        now.difference(last) < slowInterval) {
      return;
    }
    _lastCheck = now;
    _checking = true;
    try {
      final grid = await check(waterbodyId);
      if (_generation != generation || grid == null) return;
      if (!grid.isPending) stop();
      onGrid(waterbodyId, grid);
    } on AppFailure {
      // Offline for now: the next tick tries again.
    } finally {
      _checking = false;
    }
  }
}
