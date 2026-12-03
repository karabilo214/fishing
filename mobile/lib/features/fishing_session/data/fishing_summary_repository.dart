import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:fishtactix/core/db/app_database.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/data/fishing_session_repository.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_summary.dart';
import 'package:fishtactix/features/media/data/media_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final fishingSummaryRepositoryProvider = Provider<FishingSummaryRepository>((
  ref,
) {
  final repo = FishingSummaryRepository(
    ref.watch(appDatabaseProvider),
    isOwner: (owner) => ref.read(mediaOwnerContextProvider).ownerId == owner,
    epoch: () => ref.read(mediaOwnerContextProvider).sessionEpoch,
  );
  ref.onDispose(repo.dispose);
  return repo;
});
// Explicit family arguments specify the public owner/session key and result.
// ignore: specify_nonobvious_property_types
final fishingSessionSummaryProvider = StreamProvider.autoDispose
    .family<FishingSessionSummary?, FishingSessionKey>((ref, key) {
      ref.watch(mediaOwnerContextProvider);
      return ref
          .watch(fishingSummaryRepositoryProvider)
          .watch(key.owner, key.id);
    });

class FishingSummaryRepository {
  new(this.db, {required this.isOwner, required this.epoch});
  final AppDatabase db;
  final bool Function(String) isOwner;
  final int Function() epoch;
  bool _closed = false;
  void dispose() => _closed = true;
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
    final values = {for (final row in rows) row.key: row.value};
    if (values.containsKey('session_ending') ||
        values['session_generation'] != generation) {
      return false;
    }
    if (owner == 'guest') {
      return values['account'] == null && values['guest_mode'] == '1';
    }
    try {
      final account = jsonDecode(values['account'] ?? 'null');
      return account is Map<String, Object?> && account['id'] == owner;
    } on FormatException {
      return false;
    }
  }

  Future<FishingSessionSummary?> read(String owner, String sessionId) async {
    final captured = epoch();
    if (_closed) return null;
    final generation = await _generation();
    return await _read(owner, sessionId, captured, generation);
  }

  Stream<FishingSessionSummary?> watch(String owner, String sessionId) async* {
    final captured = epoch();
    if (_closed) {
      yield null;
      return;
    }
    final generation = await _generation();
    yield* db
        .customSelect(
          'SELECT 1 AS completed_fishing_summary_changed',
          readsFrom: {
            db.fishingSessions,
            db.fishingEvents,
            db.catchDetails,
            db.fishingCompletionEvidence,
            db.syncState,
          },
        )
        .watch()
        .asyncMap((_) => _read(owner, sessionId, captured, generation));
  }

  Future<FishingSessionSummary?> _read(
    String owner,
    String sessionId,
    int captured,
    String? generation,
  ) => db.transaction(() async {
    if (!await _allowed(owner, captured, generation)) return null;
    final row =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(sessionId)))
            .getSingleOrNull();
    if (row == null || row.status != 'completed') return null;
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
        return null;
      }
      final eventRows =
          await (db.select(db.fishingEvents)
                ..where(
                  (r) =>
                      r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
                )
                ..orderBy([
                  (r) => OrderingTerm.asc(r.occurredAt),
                  (r) => OrderingTerm.asc(r.localOrdinal),
                  (r) => OrderingTerm.asc(r.id),
                ]))
              .get();
      final events = <FishingSessionEvent>[];
      for (final raw in eventRows) {
        final event = FishingSessionEvent.fromJson(
          catchObject(jsonDecode(raw.payload)),
        );
        if (event.ownerId != owner ||
            event.sessionId != sessionId ||
            event.id != raw.id ||
            event.version != raw.version ||
            event.localOrdinal != raw.localOrdinal ||
            event.type.wire != raw.type ||
            event.deleted != raw.deleted ||
            event.occurredAt != raw.occurredAt) {
          return null;
        }
        events.add(event);
      }
      final eventById = {for (final event in events) event.id: event};
      final detailRows = events.isEmpty
          ? <CatchDetailRow>[]
          : await (db.select(db.catchDetails)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.eventId.isInQuery(
                        db.selectOnly(db.fishingEvents)
                          ..addColumns([db.fishingEvents.id])
                          ..where(
                            db.fishingEvents.ownerId.equals(owner) &
                                db.fishingEvents.sessionId.equals(sessionId),
                          ),
                      ),
                ))
                .get();
      final details = <String, FishingCatchDetails>{};
      for (final raw in detailRows) {
        final detail = FishingCatchDetails.fromJson(
          catchObject(jsonDecode(raw.payload)),
        );
        final event = eventById[raw.eventId];
        if (detail.ownerId != owner ||
            detail.sessionId != sessionId ||
            raw.sessionId != sessionId ||
            detail.eventId != raw.eventId ||
            detail.version != raw.version ||
            detail.deleted != raw.deleted ||
            detail.createdAt != raw.createdAt ||
            detail.updatedAt != raw.updatedAt ||
            event?.type != FishingEventType.catchMark ||
            event!.deleted != detail.deleted) {
          return null;
        }
        if (!detail.deleted) details[detail.eventId] = detail;
      }
      final completionRow =
          await (db.select(db.fishingCompletionEvidence)..where(
                (r) => r.ownerId.equals(owner) & r.sessionId.equals(sessionId),
              ))
              .getSingleOrNull();
      FishingAutoCompletionEvidence? completion;
      var completionEvidenceUnavailable = false;
      if (completionRow != null) {
        try {
          final parsed = FishingAutoCompletionEvidence(
            catchObject(jsonDecode(completionRow.payload)),
          );
          if (parsed.ownerId != owner ||
              parsed.sessionId != sessionId ||
              parsed.detectedAt != session.endedAt) {
            completionEvidenceUnavailable = true;
          } else {
            completion = parsed;
          }
        } on Object {
          // Optional derived evidence must not erase valid factual history.
          completionEvidenceUnavailable = true;
        }
      }
      if (!await _allowed(owner, captured, generation)) return null;
      return FishingSessionSummary(
        completionEvidence: completion,
        completionEvidenceUnavailable: completionEvidenceUnavailable,
        session: session,
        events: events,
        details: details,
      );
    } on Object {
      return null;
    }
  });
}
