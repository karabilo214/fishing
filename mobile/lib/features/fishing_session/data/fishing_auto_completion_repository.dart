import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_sync_store.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/map/domain/waterbody_auto_boundary.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final fishingAutoCompletionRepositoryProvider =
    Provider<FishingAutoCompletionRepository>((ref) {
      final repo = FishingAutoCompletionRepository(
        ref.watch(appDatabaseProvider),
        isOwner: (owner) =>
            ref.read(mediaOwnerContextProvider).ownerId == owner,
        epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
      );
      ref.onDispose(repo.dispose);
      return repo;
    });
// Explicit owner/result family arguments specify the provider's public type.
// ignore: specify_nonobvious_property_types
final fishingAutoEnabledProvider = StreamProvider.autoDispose
    .family<bool, String>((ref, owner) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingAutoCompletionRepositoryProvider)
          .watchEnabled(owner);
    });

class _AutoCancelled implements Exception {
  const new();
}

class _AutoRun {
  new(this.id, this.epoch, this.generation);
  final String id;
  final int epoch;
  final String? generation;
  Duration? lastMono;
  Duration? candidateMono;
  DateTime? lastObserved;
  DateTime? candidateAt;
  String? revision;
  int candidateVersion = 0;
  void clear() {
    candidateMono = null;
    candidateAt = null;
    revision = null;
    candidateVersion = 0;
  }
}

class FishingAutoCompletionRepository {
  new(
    this.db, {
    required this.isOwner,
    required this.epoch,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;
  static const fixDeadline = Duration(seconds: 60);
  static const waitingTime = Duration(minutes: 30);
  final AppDatabase db;
  final bool Function(String) isOwner;
  final int Function() epoch;
  final DateTime Function() clock;
  final Map<String, _AutoRun> _runs = {};
  final Map<String, ({String id, Object token})> _pendingStarts = {};
  bool _closed = false;
  Future<void> _tail = Future.value();
  void dispose() {
    _closed = true;
    _runs.clear();
    _pendingStarts.clear();
  }

  Future<String?> _generation() =>
      (db.select(db.syncState)
            ..where((r) => r.key.equals('session_generation')))
          .map((r) => r.value)
          .getSingleOrNull();
  Future<bool> _allowed(String owner, int captured, String? generation) async {
    if (_closed || captured != epoch() || !isOwner(owner)) return false;
    final rows =
        await (db.select(db.syncState)..where(
              (r) => r.key.isIn([
                'account',
                'guest_mode',
                'session_ending',
                'session_generation',
              ]),
            ))
            .get();
    if (_closed || captured != epoch() || !isOwner(owner)) return false;
    final state = {for (final row in rows) row.key: row.value};
    if (state.containsKey('session_ending') ||
        state['session_generation'] != generation) {
      return false;
    }
    if (owner == 'guest') {
      return state['account'] == null && state['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(state['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  Future<bool> _runAllowed(String owner, _AutoRun run) async =>
      identical(_runs[owner], run) &&
      await _allowed(owner, run.epoch, run.generation) &&
      identical(_runs[owner], run);
  Future<bool> _enabled(String owner) async =>
      (await (db.select(
        db.fishingAutoPreferences,
      )..where((r) => r.ownerId.equals(owner))).getSingleOrNull())?.enabled ??
      true;
  Stream<bool> watchEnabled(String owner) async* {
    final captured = epoch();
    if (_closed) {
      yield false;
      return;
    }
    final generation = await _generation();
    yield* db
        .customSelect(
          'SELECT 1 AS fishing_auto_preferences_changed',
          readsFrom: {db.fishingAutoPreferences, db.syncState},
        )
        .watch()
        .asyncMap(
          (_) async =>
              await _allowed(owner, captured, generation) &&
              await _enabled(owner),
        );
  }

  Future<bool> setEnabled(String owner, bool enabled) async {
    if (!enabled) {
      _runs.remove(owner);
      _pendingStarts.remove(owner);
    }
    final captured = epoch();
    if (_closed) return false;
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        if (!await _allowed(owner, captured, generation)) {
          throw const _AutoCancelled();
        }
        final old = await (db.select(
          db.fishingAutoPreferences,
        )..where((r) => r.ownerId.equals(owner))).getSingleOrNull();
        if (old?.enabled != enabled) {
          await db
              .into(db.fishingAutoPreferences)
              .insertOnConflictUpdate(
                FishingAutoPreferencesCompanion.insert(
                  ownerId: owner,
                  enabled: enabled,
                  version: (old?.version ?? 0) + 1,
                  updatedAt: clock().toUtc(),
                ),
              );
        }
        if (!enabled) {
          await (db.delete(
            db.fishingAutoCandidates,
          )..where((r) => r.ownerId.equals(owner))).go();
        }
        if (!await _allowed(owner, captured, generation)) {
          throw const _AutoCancelled();
        }
        return true;
      });
    } on _AutoCancelled {
      return false;
    }
  }

  WaterbodyAutoBoundary _cachedBoundary(
    Map<String, Object?> details,
    String id,
  ) {
    final boundary = WaterbodyAutoBoundary.fromJson(
      catchObject(details['auto_completion_boundary']),
      waterbodyId: id,
    );
    final source = catchObject(details['source']);
    if (details['id'] != id ||
        details['kind'] != boundary.kind ||
        source['id'] != boundary.sourceId ||
        source['record'] != boundary.sourceRecord) {
      throw const FormatException('Boundary context mismatch.');
    }
    return boundary;
  }

  Future<String?> unavailableReason(String owner, String sessionId) async {
    final captured = epoch();
    if (_closed) return 'observation_unavailable';
    final generation = await _generation();
    return await db.transaction(() async {
      if (!await _allowed(owner, captured, generation)) {
        return 'observation_unavailable';
      }
      if (!await _enabled(owner)) return 'disabled';
      final row =
          await (db.select(
                db.fishingSessions,
              )..where((r) => r.ownerId.equals(owner) & r.id.equals(sessionId)))
              .getSingleOrNull();
      if (row == null || row.status != 'active') return 'session_inactive';
      try {
        final session = FishingSession.fromJson(
          catchObject(jsonDecode(row.payload)),
        );
        if (session.ownerId != owner ||
            session.id != sessionId ||
            session.version != row.version ||
            session.status != row.status ||
            session.startedAt != row.startedAt ||
            session.endedAt != row.endedAt) {
          return 'observation_unavailable';
        }
        final body = session.input.waterbodyId;
        if (body == null) return 'boundary_unavailable';
        final card = await (db.select(
          db.waterbodyCards,
        )..where((r) => r.id.equals(body))).getSingleOrNull();
        final details = catchObject(jsonDecode(card?.details ?? 'null'));
        _cachedBoundary(details, body);
        return await _allowed(owner, captured, generation)
            ? null
            : 'observation_unavailable';
      } on Object {
        return 'boundary_unavailable';
      }
    });
  }

  Future<bool> startRun(String owner, String runId) async {
    _runs.remove(owner);
    final token = Object();
    _pendingStarts[owner] = (id: runId, token: token);
    if (!RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
            .hasMatch(runId) ||
        _closed) {
      return false;
    }
    final captured = epoch();
    final generation = await _generation();
    try {
      return await db.transaction(() async {
        if (!identical(_pendingStarts[owner]?.token, token) ||
            !await _allowed(owner, captured, generation) ||
            !await _enabled(owner)) {
          return false;
        }
        await (db.delete(
          db.fishingAutoCandidates,
        )..where((r) => r.ownerId.equals(owner))).go();
        if (!await _allowed(owner, captured, generation)) {
          throw const _AutoCancelled();
        }
        if (!identical(_pendingStarts[owner]?.token, token)) {
          throw const _AutoCancelled();
        }
        _pendingStarts.remove(owner);
        _runs[owner] = _AutoRun(runId, captured, generation);
        return true;
      });
    } on _AutoCancelled {
      return false;
    }
  }

  Future<void> reset(
    String owner,
    String runId, {
    String reason = 'interrupted',
  }) async {
    final pending = _pendingStarts[owner];
    if (pending?.id == runId) _pendingStarts.remove(owner);
    final run = _runs[owner];
    if (run == null || run.id != runId) return;
    _runs.remove(owner); // Synchronous cancellation before the first await.
    if (_closed) return;
    await db.transaction(() async {
      if (!await _allowed(owner, run.epoch, run.generation)) return;
      await (db.delete(
        db.fishingAutoCandidates,
      )..where((r) => r.ownerId.equals(owner))).go();
    });
  }

  Future<FishingAutoCompletionEvidence?> readEvidence(
    String owner,
    String sessionId,
  ) async {
    final captured = epoch();
    if (_closed) return null;
    final generation = await _generation();
    return await db.transaction(() async {
      if (!await _allowed(owner, captured, generation)) return null;
      final row =
          await (db.select(db.fishingCompletionEvidence)..where(
                (r) => r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
              ))
              .getSingleOrNull();
      if (row == null) return null;
      try {
        final value = FishingAutoCompletionEvidence(
          catchObject(jsonDecode(row.payload)),
        );
        return value.ownerId == owner &&
                value.sessionId == sessionId &&
                await _allowed(owner, captured, generation)
            ? value
            : null;
      } on Object {
        return null;
      }
    });
  }

  Stream<FishingAutoCompletionEvidence?> watchEvidence(
    String owner,
    String sessionId,
  ) async* {
    final captured = epoch();
    if (_closed) {
      yield null;
      return;
    }
    final generation = await _generation();
    yield* db
        .customSelect(
          'SELECT 1 AS fishing_completion_evidence_changed',
          readsFrom: {db.fishingCompletionEvidence, db.syncState},
        )
        .watch()
        .asyncMap((_) async {
          if (!await _allowed(owner, captured, generation)) return null;
          final value = await readEvidence(owner, sessionId);
          return await _allowed(owner, captured, generation) ? value : null;
        });
  }

  Future<FishingAutoObservation> observe(
    String owner,
    String sessionId, {
    required String runId,
    required AutoFishingFix fix,
    required Duration monotonicElapsed,
  }) {
    final run = _runs[owner];
    final result = _tail.then(
      (_) => _observe(owner, sessionId, runId, fix, monotonicElapsed, run),
    );
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<FishingAutoObservation> _observe(
    String owner,
    String sessionId,
    String runId,
    AutoFishingFix fix,
    Duration mono,
    _AutoRun? run,
  ) async {
    const unavailable = FishingAutoObservation(
      FishingAutoStatus.unavailable,
      reason: 'observation_unavailable',
    );
    if (_closed ||
        run == null ||
        run.id != runId ||
        !await _runAllowed(owner, run)) {
      return unavailable;
    }
    try {
      return await db.transaction(() async {
        if (!await _runAllowed(owner, run)) throw const _AutoCancelled();
        Future<FishingAutoObservation> clear(String reason) async {
          run.clear();
          await (db.delete(db.fishingAutoCandidates)..where(
                (r) => r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
              ))
              .go();
          if (!await _runAllowed(owner, run)) throw const _AutoCancelled();
          return FishingAutoObservation(
            FishingAutoStatus.unavailable,
            reason: reason,
          );
        }

        if (!await _enabled(owner)) return await clear('disabled');
        final now = clock().toUtc();
        if (!fix.valid ||
            mono.isNegative ||
            fix.receivedAt.isAfter(now) ||
            now.difference(fix.receivedAt) >= fixDeadline ||
            fix.observedAt.isAfter(fix.receivedAt) ||
            fix.receivedAt.difference(fix.observedAt) >= fixDeadline ||
            run.lastMono != null && mono <= run.lastMono! ||
            run.lastObserved != null &&
                !fix.observedAt.isAfter(run.lastObserved!)) {
          return await clear('invalid_fix');
        }
        if (run.candidateAt != null && now.isBefore(run.candidateAt!)) {
          return await clear('invalid_clock');
        }
        final gap = run.lastMono != null && mono - run.lastMono! >= fixDeadline;
        run
          ..lastMono = mono
          ..lastObserved = fix.observedAt;
        final row =
            await (db.select(db.fishingSessions)..where(
                  (r) => r.ownerId.equals(owner) & r.id.equals(sessionId),
                ))
                .getSingleOrNull();
        if (row == null || row.status != 'active') {
          return await clear('session_inactive');
        }
        final session = FishingSession.fromJson(
          catchObject(jsonDecode(row.payload)),
        );
        if (session.id != sessionId ||
            session.ownerId != owner ||
            session.version != row.version ||
            session.status != row.status ||
            session.startedAt != row.startedAt ||
            session.endedAt != row.endedAt) {
          return await clear('invalid_session');
        }
        final waterbody = session.input.waterbodyId;
        if (waterbody == null) return await clear('boundary_unavailable');
        final card = await (db.select(
          db.waterbodyCards,
        )..where((r) => r.id.equals(waterbody))).getSingleOrNull();
        WaterbodyAutoBoundary boundary;
        try {
          final details = catchObject(jsonDecode(card?.details ?? 'null'));
          boundary = _cachedBoundary(details, waterbody);
        } on Object {
          return await clear('boundary_unavailable');
        }
        final distance = boundary.distanceMeters(fix.latitude, fix.longitude);
        if (!distance.isFinite) return await clear('boundary_unavailable');
        if (distance - fix.accuracyM <= boundary.thresholdM) {
          await clear('returned');
          return const FishingAutoObservation(FishingAutoStatus.inside);
        }
        final stored =
            await (db.select(db.fishingAutoCandidates)..where(
                  (r) =>
                      r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
                ))
                .getSingleOrNull();
        if (gap ||
            run.revision != boundary.revision ||
            stored == null ||
            stored.version != run.candidateVersion) {
          run.clear();
        }
        run.candidateAt ??= fix.receivedAt;
        run.candidateMono ??= mono;
        run.revision = boundary.revision;
        final version = (stored?.version ?? 0) + 1;
        final receipt = <String, Object?>{
          'schema_version': 'fishing-auto-candidate/v1',
          'owner_id': owner,
          'session_id': sessionId,
          'version': version,
          'run_id': runId,
          'waterbody_id': waterbody,
          'kind': boundary.kind,
          'basis': 'mapped_source_contour',
          'candidate_at': run.candidateAt!.toIso8601String(),
          'observed_at': fix.observedAt.toIso8601String(),
          'received_at': fix.receivedAt.toIso8601String(),
          'revision': boundary.revision,
          'geometry_sha256': boundary.geometrySha256,
          'source_id': boundary.sourceId,
          'source_record': boundary.sourceRecord,
          'distance_m': distance,
          'accuracy_m': fix.accuracyM,
          'threshold_m': boundary.thresholdM,
        };
        await db
            .into(db.fishingAutoCandidates)
            .insertOnConflictUpdate(
              FishingAutoCandidatesCompanion.insert(
                ownerId: owner,
                sessionId: sessionId,
                version: version,
                payload: jsonEncode(receipt),
              ),
            );
        run.candidateVersion = version;
        if (!await _runAllowed(owner, run) || !await _enabled(owner)) {
          throw const _AutoCancelled();
        }
        if (mono - run.candidateMono! < waitingTime) {
          return FishingAutoObservation(
            FishingAutoStatus.waiting,
            candidateAt: run.candidateAt,
          );
        }
        final detectedAt = clock().toUtc();
        if (detectedAt.isBefore(fix.receivedAt) ||
            detectedAt.difference(fix.receivedAt) >= fixDeadline) {
          return await clear('invalid_fix');
        }
        if (detectedAt.isBefore(session.startedAt) ||
            detectedAt.isBefore(run.candidateAt!)) {
          return await clear('invalid_clock');
        }
        final children =
            await (db.select(db.fishingEvents)..where(
                  (r) =>
                      r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
                ))
                .get();
        for (final child in children) {
          final event = FishingSessionEvent.fromJson(
            catchObject(jsonDecode(child.payload)),
          );
          if (event.ownerId != owner ||
              event.sessionId != sessionId ||
              event.id != child.id ||
              event.version != child.version ||
              event.deleted != child.deleted ||
              event.type.wire != child.type ||
              event.localOrdinal != child.localOrdinal ||
              event.occurredAt != child.occurredAt ||
              detectedAt.isBefore(event.recordedAt) ||
              event.pointReceivedAt != null &&
                  detectedAt.isBefore(event.pointReceivedAt!)) {
            return await clear('invalid_clock');
          }
        }
        final evidence = FishingAutoCompletionEvidence({
          ...receipt,
          'schema_version': 'fishing-auto-completion/v1',
          'origin': 'auto_distance',
          'detected_at': detectedAt.toIso8601String(),
          'waiting_seconds': 1800,
        });
        final completed = FishingSession(
          id: session.id,
          ownerId: owner,
          version: session.version + 1,
          startedAt: session.startedAt,
          endedAt: detectedAt,
          input: session.input,
          initialSnapshot: session.initialSnapshot,
        );
        final preserved = completed.toJson();
        final original = jsonDecode(row.payload) as Map<String, Object?>;
        for (final key in ['started_at', 'input', 'initial_snapshot']) {
          preserved[key] = original[key];
        }
        final completedRows =
            await (db.update(db.fishingSessions)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.id.equals(sessionId) &
                      r.version.equals(session.version) &
                      r.status.equals('active'),
                ))
                .write(
                  FishingSessionsCompanion(
                    version: Value(completed.version),
                    status: const Value('completed'),
                    endedAt: Value(detectedAt),
                    payload: Value(jsonEncode(preserved)),
                  ),
                );
        if (completedRows != 1) throw const _AutoCancelled();
        await db
            .into(db.fishingCompletionEvidence)
            .insert(
              FishingCompletionEvidenceCompanion.insert(
                ownerId: owner,
                sessionId: sessionId,
                payload: jsonEncode(evidence.data),
              ),
            );
        await FishingSyncStore(db).session(owner, sessionId);
        await (db.delete(db.fishingAutoCandidates)..where(
              (r) => r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
            ))
            .go();
        if (!await _runAllowed(owner, run)) throw const _AutoCancelled();
        final finalTime = clock().toUtc();
        if (finalTime.isBefore(detectedAt) ||
            finalTime.difference(fix.receivedAt) >= fixDeadline) {
          throw const _AutoCancelled();
        }
        run.clear();
        return FishingAutoObservation(
          FishingAutoStatus.completed,
          evidence: evidence,
          candidateAt: evidence.candidateAt,
        );
      });
    } on _AutoCancelled {
      return unavailable;
    } on FormatException {
      await reset(owner, runId);
      return unavailable;
      // Corrupt cached JSON is a failed observation, never a completion.
      // ignore: avoid_catching_errors
    } on TypeError {
      await reset(owner, runId);
      return unavailable;
    }
  }
}
