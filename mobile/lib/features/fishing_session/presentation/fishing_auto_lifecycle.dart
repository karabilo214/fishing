import 'dart:async';

import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Owns foreground observation for the whole app, independently of its tab.
class FishingAutoLifecycle extends ConsumerStatefulWidget {
  const new({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<FishingAutoLifecycle> createState() => _LifecycleState();
}

class _LifecycleState extends ConsumerState<FishingAutoLifecycle> {
  AppLifecycleListener? _listener;
  FishingAutoCoordinator? _coordinator;

  @override
  void initState() {
    super.initState();
    if (!ref.read(fishingAutoRuntimeEnabledProvider)) return;
    _coordinator = ref.read(fishingAutoCoordinatorProvider);
    _listener = AppLifecycleListener(onStateChange: _changed);
    _changed(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.detached,
    );
  }

  void _changed(AppLifecycleState state) {
    final coordinator = _coordinator;
    if (coordinator == null) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(coordinator.resume());
    } else {
      // Pause invalidates the in-memory run before any asynchronous cleanup.
      coordinator.pause();
    }
  }

  @override
  void dispose() {
    _listener?.dispose();
    _coordinator?.pause();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
