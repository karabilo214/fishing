import 'dart:async';
import 'dart:isolate';

import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_bundle.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';

class ActivityWorker {
  final _messages = ReceivePort();
  final _ready = Completer<HybridBundle>();
  final _pending = <int, Completer<Map<String, HybridAssessment>>>{};
  Isolate? _isolate;
  SendPort? _requests;
  var _nextId = 0;
  var _closed = false;

  Future<HybridBundle> start(String model, String experience) {
    _messages.listen(_onMessage);
    unawaited(_spawn(model, experience));
    return _ready.future;
  }

  Future<void> _spawn(String model, String experience) async {
    try {
      final isolate = await Isolate.spawn(
        _run,
        (_messages.sendPort, model, experience),
        onError: _messages.sendPort,
        onExit: _messages.sendPort,
        debugName: 'activity-model',
      );
      if (_closed) {
        isolate.kill(priority: Isolate.immediate);
      } else {
        _isolate = isolate;
      }
    } on Object catch (error, stack) {
      _stop(error, stack);
    }
  }

  void _onMessage(dynamic message) {
    switch (message) {
      case (final SendPort port, final HybridBundle bundle):
        _requests = port;
        _ready.complete(bundle);
      case (final int id, final Map<String, HybridAssessment> result):
        _pending.remove(id)?.complete(result);
      case (final int id, final String description, final String stack):
        _pending
            .remove(id)
            ?.completeError(
              RemoteError(description, stack),
              StackTrace.fromString(stack),
            );
      case [final String description, final String stack]:
        _stop(RemoteError(description, stack), StackTrace.fromString(stack));
      case null:
        close();
    }
  }

  Future<Map<String, HybridAssessment>> assess(ActivityRequest request) {
    final port = _requests;
    if (_closed || port == null) {
      return Future.error(StateError('Activity worker unavailable'));
    }
    final id = _nextId++;
    final response = Completer<Map<String, HybridAssessment>>();
    _pending[id] = response;
    port.send((id, request));
    return response.future;
  }

  void close() =>
      _stop(StateError('Activity worker closed'), StackTrace.current);

  void _stop(Object error, StackTrace stack) {
    if (_closed) return;
    _closed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _messages.close();
    if (!_ready.isCompleted) _ready.completeError(error, stack);
    for (final response in _pending.values) {
      response.completeError(error, stack);
    }
    _pending.clear();
  }
}

void _run((SendPort, String, String) setup) {
  final (output, model, experience) = setup;
  final bundle = HybridBundle.runtime(
    model,
    experience: FishingExperienceEngine(experience),
  );
  final requests = ReceivePort();
  output.send((requests.sendPort, bundle));

  final models = <ActivitySpecies, HybridActivityModel?>{};
  final cache =
      <(String, DateTime, String, ActivitySpecies), HybridAssessment>{};
  const capacity = 2048;

  requests.listen((message) {
    final (id, request) = message as (int, ActivityRequest);
    try {
      final results = <String, HybridAssessment>{};
      for (final fish in request.species) {
        final model = models.putIfAbsent(
          fish,
          () => bundle.modelFor(fish.name, family: fish.family),
        );
        if (model == null) continue;
        final key = (request.waterbody, request.at, request.factsKey, fish);
        final assessment =
            cache.remove(key) ?? model.assess(request.at, request.facts);
        cache[key] = assessment;
        if (cache.length > capacity) cache.remove(cache.keys.first);
        results[fish.name] = assessment;
      }
      output.send((id, results));
    } on Object catch (error, stack) {
      output.send((id, error.toString(), stack.toString()));
    }
  });
}
