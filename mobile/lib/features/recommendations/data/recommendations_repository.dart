import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/core/db/tables.dart';
import 'package:fishtactix/core/network/api_client.dart';
import 'package:fishtactix/core/network/app_failure.dart';
import 'package:fishtactix/core/session/session_controller.dart';
import 'package:fishtactix/core/session/session_state.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:uuid/uuid.dart';

/// Explicit requests have a durable key. Reads and resume never create a new
/// key.
class RecommendationOperations<
  S extends RecommendationContext,
  T extends RecommendationResult
> {
  new(
    AppDatabase db,
    ApiClient api, {
    required this.isOwner,
    required this.readPath,
    required this.operationType,
    required this.deliveryField,
    required this.decode,
    DateTime Function()? clock,
  }) : _db = db,
       _api = api,
       _clock = clock ?? DateTime.now;

  final String readPath;
  final String operationType;
  final String deliveryField;
  final T Function(S, Map<String, Object?>) decode;
  final AppDatabase _db;
  final ApiClient _api;
  final bool Function(String) isOwner;
  final DateTime Function() _clock;
  bool _closed = false;
  final Set<String> _busy = {};

  void dispose() => _closed = true;

  Stream<SavedRecommendation<T>> watch(S scope) =>
      (_db.select(_db.recommendationSnapshots)..where(
            (r) => r.userId.equals(scope.userId) & r.scopeKey.equals(scope.key),
          ))
          .watchSingleOrNull()
          .map((row) {
            T? answer;
            if (!_closed && isOwner(scope.userId)) {
              final payload = row?.payload;
              if (payload != null) {
                try {
                  answer = _decode(scope, jsonDecode(payload));
                } on Object {
                  answer = null;
                }
              }
            }
            return SavedRecommendation(
              answer: answer,
              confirmedCurrent: answer != null && (row?.isCurrent ?? false),
              checkedAt: row?.checkedAt,
            );
          });

  Stream<RecommendationRequestRow?> watchRequest(S scope) =>
      (_db.select(_db.recommendationRequests)..where(
            (r) => r.userId.equals(scope.userId) & r.scopeKey.equals(scope.key),
          ))
          .watchSingleOrNull()
          .map((row) => !_closed && isOwner(scope.userId) ? row : null);

  Future<void> refresh(S scope) async {
    await _requireOwner(scope);
    try {
      final response = await _api.get(
        readPath,
        query: scope.query,
        accountId: scope.userId,
      );
      if (_closed || !isOwner(scope.userId)) return;
      final data = response['data'];
      if (data != null) _decode(scope, data);
      await _guarded(scope, () async {
        final old = await _snapshot(scope);
        await _db
            .into(_db.recommendationSnapshots)
            .insertOnConflictUpdate(
              RecommendationSnapshotsCompanion.insert(
                userId: scope.userId,
                scopeKey: scope.key,
                payload: Value(data == null ? old?.payload : jsonEncode(data)),
                isCurrent: Value(data != null),
                checkedAt: _clock().toUtc(),
              ),
            );
      });
    } on Object {
      await _guarded(
        scope,
        () =>
            (_db.update(_db.recommendationSnapshots)..where(
                  (r) =>
                      r.userId.equals(scope.userId) &
                      r.scopeKey.equals(scope.key),
                ))
                .write(
                  const RecommendationSnapshotsCompanion(
                    isCurrent: Value(false),
                  ),
                ),
      );
      rethrow;
    }
  }

  /// Called only by an explicit button. A pending operation keeps its old key.
  Future<void> request(S scope) async {
    await _requireOwner(scope);
    await _guarded(scope, () async {
      final old = await _request(scope);
      if (old != null && pending(old.phase)) return;
      await _db
          .into(_db.recommendationRequests)
          .insertOnConflictUpdate(
            RecommendationRequestsCompanion.insert(
              userId: scope.userId,
              scopeKey: scope.key,
              requestKey: const Uuid().v4(),
              phase: RecommendationRequestPhase.waiting,
              operationId: const Value(null),
              errorCode: const Value(null),
              quotaUnits: const Value(null),
              updatedAt: _clock().toUtc(),
            ),
          );
    });
    await resume(scope, allowPost: true);
  }

  /// Resumes an already authorised request; never starts an unsolicited
  /// analysis.
  Future<void> resume(S scope, {bool allowPost = false}) async {
    await _requireOwner(scope);
    final work = '${scope.userId}:${scope.key}';
    if (!_busy.add(work)) return;
    try {
      final request = await _request(scope);
      if (request == null || !pending(request.phase)) return;
      if (request.operationId == null && !allowPost) return;
      await _requireOwner(scope);
      final response = request.operationId == null
          ? await _api.post(
              '$readPath/generate',
              data: scope.query,
              idempotencyKey: request.requestKey,
              accountId: scope.userId,
            )
          : await _api.get(
              '/operations/${request.operationId}',
              accountId: scope.userId,
            );
      await _requireOwner(scope);
      final data = response['data'];
      if (data is! Map<String, Object?>) _invalid();
      if (data.containsKey(deliveryField)) {
        await _complete(scope, request, data, current: true);
        return;
      }
      final id = data['id'];
      final state = data['status'];
      if (id is! String ||
          !RegExp(r'^[a-fA-F0-9]{8}(?:-[a-fA-F0-9]{4}){3}-[a-fA-F0-9]{12}$')
              .hasMatch(id) ||
          data['type'] != operationType ||
          !const [
            'pending',
            'running',
            'succeeded',
            'failed',
          ].contains(state)) {
        _invalid();
      }
      if (state == 'succeeded') {
        final result = data['result'];
        if (result is! Map<String, Object?>) _invalid();
        await _saveRequest(
          scope,
          request.requestKey,
          RecommendationRequestsCompanion(operationId: Value(id)),
        );
        await _complete(scope, request, result, current: false);
        // An operation is historical; confirm current conditions separately
        // for display.
        try {
          await refresh(scope);
        } on AppFailure {
          /* Keep the saved result. */
        }
      } else if (state == 'failed') {
        final error = data['error'];
        final code = error is Map<String, Object?> ? error['code'] : null;
        await _saveRequest(
          scope,
          request.requestKey,
          RecommendationRequestsCompanion(
            operationId: Value(id),
            phase: const Value(RecommendationRequestPhase.failed),
            errorCode: Value(code is String ? code : 'ai_provider_unavailable'),
            quotaUnits: const Value(0),
            updatedAt: Value(_clock().toUtc()),
          ),
        );
      } else {
        await _saveRequest(
          scope,
          request.requestKey,
          RecommendationRequestsCompanion(
            operationId: Value(id),
            phase: Value(
              state == 'running'
                  ? RecommendationRequestPhase.running
                  : RecommendationRequestPhase.queued,
            ),
            errorCode: const Value(null),
            updatedAt: Value(_clock().toUtc()),
          ),
        );
      }
    } on AppFailure catch (failure) {
      if (_closed || !isOwner(scope.userId)) rethrow;
      final row = await _request(scope);
      if (row != null) {
        final terminal =
            failure is ApiFailure &&
            (failure.status < 500 ||
                failure.code == 'ai_provider_unavailable') &&
            !const [
              'idempotency_key_in_flight',
              'too_many_requests',
            ].contains(failure.code);
        await _saveRequest(
          scope,
          row.requestKey,
          RecommendationRequestsCompanion(
            phase: terminal
                ? const Value(RecommendationRequestPhase.failed)
                : const Value.absent(),
            errorCode: Value(
              failure is ApiFailure ? failure.code : 'network_unknown',
            ),
            quotaUnits:
                failure is ApiFailure &&
                    row.operationId == null &&
                    const [
                      'quota_exhausted',
                      'ai_provider_unavailable',
                    ].contains(failure.code)
                ? const Value(0)
                : const Value.absent(),
            updatedAt: Value(_clock().toUtc()),
          ),
        );
      }
      rethrow;
    } finally {
      _busy.remove(work);
    }
  }

  Future<void> _complete(
    S scope,
    RecommendationRequestRow request,
    Map<String, Object?> data, {
    required bool current,
  }) async {
    _decode(scope, data);
    final units = data['quota_units'];
    if (units is! int || (units != 0 && units != 1)) _invalid();
    await _guarded(scope, () async {
      await _db
          .into(_db.recommendationSnapshots)
          .insertOnConflictUpdate(
            RecommendationSnapshotsCompanion.insert(
              userId: scope.userId,
              scopeKey: scope.key,
              payload: Value(jsonEncode(data)),
              isCurrent: Value(current),
              checkedAt: _clock().toUtc(),
            ),
          );
      await _updateRequest(
        scope,
        request.requestKey,
        RecommendationRequestsCompanion(
          phase: const Value(RecommendationRequestPhase.succeeded),
          errorCode: const Value(null),
          quotaUnits: Value(units),
          updatedAt: Value(_clock().toUtc()),
        ),
      );
    });
  }

  Future<void> _saveRequest(
    S scope,
    String key,
    RecommendationRequestsCompanion changes,
  ) => _guarded(scope, () => _updateRequest(scope, key, changes));

  Future<int> _updateRequest(
    S scope,
    String key,
    RecommendationRequestsCompanion changes,
  ) =>
      (_db.update(_db.recommendationRequests)..where(
            (r) =>
                r.userId.equals(scope.userId) &
                r.scopeKey.equals(scope.key) &
                r.requestKey.equals(key),
          ))
          .write(changes);

  Future<void> _guarded(S scope, Future<void> Function() write) async {
    if (_closed) return;
    await _db.transaction(() async {
      if (await _authorised(scope)) await write();
    });
  }

  Future<void> _requireOwner(S scope) async {
    if (!await _authorised(scope)) {
      throw const ApiFailure(
        status: 401,
        code: 'unauthenticated',
        title: 'Authentication required',
      );
    }
  }

  Future<bool> _authorised(S scope) async {
    if (_closed || !isOwner(scope.userId)) return false;
    final row = await (_db.select(
      _db.syncState,
    )..where((r) => r.key.equals('account'))).getSingleOrNull();
    if (_closed || !isOwner(scope.userId) || row == null) return false;
    Object? account;
    try {
      account = jsonDecode(row.value);
    } on FormatException {
      return false;
    }
    return account is Map<String, Object?> &&
        account['id'] == scope.userId &&
        account['email_verified'] == true;
  }

  Future<RecommendationSnapshotRow?> _snapshot(S scope) =>
      (_db.select(_db.recommendationSnapshots)..where(
            (r) => r.userId.equals(scope.userId) & r.scopeKey.equals(scope.key),
          ))
          .getSingleOrNull();
  Future<RecommendationRequestRow?> _request(S scope) =>
      (_db.select(_db.recommendationRequests)..where(
            (r) => r.userId.equals(scope.userId) & r.scopeKey.equals(scope.key),
          ))
          .getSingleOrNull();
  static bool pending(RecommendationRequestPhase phase) => const [
    RecommendationRequestPhase.waiting,
    RecommendationRequestPhase.queued,
    RecommendationRequestPhase.running,
  ].contains(phase);
  T _decode(S scope, Object? value) {
    try {
      if (value is! Map<String, Object?>) _invalid();
      return decode(scope, value);
    } on Object {
      _invalid();
    }
  }

  static Never _invalid() => throw const UnexpectedFailure(
    FormatException('Invalid recommendation response.'),
  );
}

class RecommendationsRepository
    extends
        RecommendationOperations<RecommendationScope, RecommendationAnswer> {
  new(super.db, super.api, {required super.isOwner, super.clock})
    : super(
        readPath: '/recommendations',
        operationType: 'ai.daily_recommendation',
        deliveryField: 'recommendation',
        decode: _daily,
      );
  static RecommendationAnswer _daily(
    RecommendationScope scope,
    Map<String, Object?> json,
  ) => RecommendationAnswer.fromJson(json);
  static bool pending(RecommendationRequestPhase phase) =>
      RecommendationOperations.pending(phase);
}

final recommendationOwnerProvider = Provider<String?>(
  (ref) => switch (ref.watch(sessionControllerProvider)) {
    SignedIn(:final account) => account.id,
    _ => null,
  },
);
final recommendationsRepositoryProvider = Provider<RecommendationsRepository>((
  ref,
) {
  final repo = RecommendationsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(apiClientProvider),
    isOwner: (owner) => ref.read(recommendationOwnerProvider) == owner,
  );
  ref.onDispose(repo.dispose);
  return repo;
});
final StreamProviderFamily<
  SavedRecommendation<RecommendationAnswer>,
  RecommendationScope
>
savedRecommendationProvider = StreamProvider.autoDispose
    .family<SavedRecommendation<RecommendationAnswer>, RecommendationScope>(
      (ref, scope) => ref.watch(recommendationsRepositoryProvider).watch(scope),
    );
final StreamProviderFamily<RecommendationRequestRow?, RecommendationScope>
recommendationRequestProvider = StreamProvider.autoDispose
    .family<RecommendationRequestRow?, RecommendationScope>(
      (ref, scope) =>
          ref.watch(recommendationsRepositoryProvider).watchRequest(scope),
    );
