part of 'fishing_session_repository.dart';

typedef _PointFixKey = ({String owner, String session, String event});
typedef _PointFixReceipt = ({int epoch, String? generation, int version});

mixin _FishingEventsRepository {
  AppDatabase get db;
  DateTime Function() get clock;
  int Function() get epoch;
  bool get _closed;
  Future<bool> _authorised(String owner);
  Future<String?> _generation();
  FishingSession? _decode(FishingSessionRow row);
  final Map<_PointFixKey, _PointFixReceipt> _pendingPointFixes = {};
  void _cancelSessionFixes(String owner, String session) =>
      _pendingPointFixes.removeWhere(
        (key, value) => key.owner == owner && key.session == session,
      );

  /// Cancels a pending sensor result, leaving the durable unknown-point mark.
  void cancelPointFix(String owner, String sessionId, String eventId) =>
      _pendingPointFixes.remove((
        owner: owner,
        session: sessionId,
        event: eventId,
      ));
  FishingSessionEvent? _event(FishingEventRow row) {
    try {
      final value = FishingSessionEvent.fromJson(
        jsonDecode(row.payload) as Map<String, Object?>,
      );
      return value.ownerId == row.ownerId &&
              value.id == row.id &&
              value.sessionId == row.sessionId &&
              value.version == row.version &&
              value.type.wire == row.type &&
              value.localOrdinal == row.localOrdinal &&
              value.deleted == row.deleted &&
              value.occurredAt == row.occurredAt
          ? value
          : null;
    } on Object {
      return null;
    }
  }

  Future<FishingSession?> _sessionForEvents(String owner, String id) async {
    final row =
        await (db.select(db.fishingSessions)
              ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
            .getSingleOrNull();
    return row == null ? null : _decode(row);
  }

  Future<List<FishingSessionEvent>?> _eventList(
    String owner,
    String session,
  ) async {
    final rows =
        await (db.select(db.fishingEvents)
              ..where(
                (r) => r.ownerId.equals(owner) & r.sessionId.equals(session),
              )
              ..orderBy([
                (r) => OrderingTerm.asc(r.occurredAt),
                (r) => OrderingTerm.asc(r.localOrdinal),
                (r) => OrderingTerm.asc(r.id),
              ]))
            .get();
    final values = <FishingSessionEvent>[];
    for (final row in rows) {
      final value = _event(row);
      if (value == null) return null;
      values.add(value);
    }
    return values;
  }

  bool _eventsNotAfter(List<FishingSessionEvent> events, DateTime time) =>
      events.every(
        (event) =>
            !time.isBefore(event.recordedAt) &&
            (event.pointReceivedAt == null ||
                !time.isBefore(event.pointReceivedAt!)),
      );
  Future<bool> _canCompleteAfterEvents(
    String owner,
    String session,
    DateTime time,
  ) async {
    final events = await _eventList(owner, session);
    return events != null && _eventsNotAfter(events, time);
  }

  FishingEventPlace _initialPlace(FishingSession session) => FishingEventPlace(
    point: session.input.section ?? session.input.point,
    source: 'initial_context',
  );
  FishingSessionEvent? _latestPoint(List<FishingSessionEvent> events) => events
      .where((e) => !e.deleted && e.type == FishingEventType.pointChange)
      .lastOrNull;
  Stream<FishingSessionActivity?> watchActivity(
    String owner,
    String sessionId,
  ) {
    final captured = epoch();
    // Drift caches by SQL/variables, not only by the dependency set.
    return db
        .customSelect(
          'SELECT 1 AS fishing_events_changed',
          readsFrom: {db.fishingSessions, db.fishingEvents, db.syncState},
        )
        .watch()
        .asyncMap((_) async {
          if (captured != epoch() || !await _authorised(owner)) return null;
          final session = await _sessionForEvents(owner, sessionId);
          if (session == null) return null;
          final events = await _eventList(owner, sessionId);
          if (events == null ||
              captured != epoch() ||
              !await _authorised(owner)) {
            return null;
          }
          return FishingSessionActivity(
            events: events,
            currentPlace: _latestPoint(events)?.place ?? _initialPlace(session),
          );
        });
  }

  Future<FishingSessionEvent?> recordBite(
    String owner,
    String sessionId, {
    required String eventId,
  }) => _append(owner, sessionId, eventId, FishingEventType.bite, null);
  Future<FishingSessionEvent?> recordBaitChange(
    String owner,
    String sessionId, {
    required String eventId,
  }) => _append(owner, sessionId, eventId, FishingEventType.baitChange, null);
  Future<FishingSessionEvent?> recordCatch(
    String owner,
    String sessionId, {
    required String eventId,
  }) => _append(owner, sessionId, eventId, FishingEventType.catchMark, null);

  /// Used only by the outer atomic catch-detail save transaction.
  Future<FishingSessionEvent?> recordCatchForDetails(
    String owner,
    String sessionId, {
    required String eventId,
  }) => _append(
    owner,
    sessionId,
    eventId,
    FishingEventType.catchMark,
    null,
    forCatchDetails: true,
  );
  Future<FishingSessionEvent?> changePoint(
    String owner,
    String sessionId, {
    required String eventId,
    required GridPoint? point,
  }) => _append(owner, sessionId, eventId, FishingEventType.pointChange, point);
  String _fingerprint(FishingEventType type, GridPoint? point) => sha256
      .convert(
        utf8.encode(jsonEncode([type.wire, point?.latitude, point?.longitude])),
      )
      .toString();
  Future<FishingInitialSnapshot> _pointSnapshot(
    String owner,
    GridPoint? point,
    DateTime time,
  ) async => point == null
      ? FishingInitialSnapshot(
          capturedAt: time,
          sections: {
            for (final key in FishingInitialSnapshot.keys)
              key: FishingSnapshotBuilder.missing('location_unknown'),
          },
        )
      : await FishingSnapshotBuilder(db)
            .capture(owner, FishingStartInput(point: point), time);
  Future<FishingSessionEvent?> _append(
    String owner,
    String sessionId,
    String id,
    FishingEventType type,
    GridPoint? point, {
    bool forCatchDetails = false,
  }) async {
    if (_closed) return null;
    final supplied = type == FishingEventType.pointChange
        ? FishingEventPlace(
            point: point,
            source: point == null ? 'reported_unknown' : 'device_grid',
          )
        : null;
    final fingerprint = _fingerprint(type, supplied?.point);
    final captured = epoch();
    final generation = await _generation();
    final occurred = clock().toUtc();
    if (captured != epoch() || !await _authorised(owner)) return null;
    try {
      return await db.transaction(() async {
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        final session = await _sessionForEvents(owner, sessionId);
        if (session == null) return null;
        final old =
            await (db.select(db.fishingEvents)
                  ..where((r) => r.ownerId.equals(owner) & r.id.equals(id)))
                .getSingleOrNull();
        if (old != null) {
          final value = _event(old);
          return value != null &&
                  value.sessionId == sessionId &&
                  value.type == type &&
                  value.requestFingerprint == fingerprint
              ? value
              : null;
        }
        if ((forCatchDetails &&
                session.endedAt != null &&
                occurred.isBefore(session.endedAt!)) ||
            (!forCatchDetails && session.status != 'active') ||
            occurred.isBefore(session.startedAt)) {
          return null;
        }
        final events = await _eventList(owner, sessionId);
        if (events == null) return null;
        if (!_eventsNotAfter(events, occurred)) return null;
        final previous = _latestPoint(events);
        final recorded = clock().toUtc();
        if (recorded.isBefore(occurred)) return null;
        final event = FishingSessionEvent(
          id: id,
          ownerId: owner,
          sessionId: sessionId,
          version: 1,
          type: type,
          occurredAt: occurred,
          recordedAt: recorded,
          localOrdinal:
              events.fold(
                0,
                (highest, event) =>
                    event.localOrdinal > highest ? event.localOrdinal : highest,
              ) +
              1,
          place: forCatchDetails && session.status == 'completed'
              ? FishingEventPlace(source: 'reported_unknown')
              : supplied ?? previous?.place ?? _initialPlace(session),
          origin: forCatchDetails ? 'catch_details' : 'quick_mark',
          lateEntry: forCatchDetails && session.status == 'completed',
          locationEventId: forCatchDetails && session.status == 'completed'
              ? null
              : type == FishingEventType.pointChange
              ? id
              : previous?.id,
          pointSnapshot: type == FishingEventType.pointChange
              ? await _pointSnapshot(owner, supplied?.point, occurred)
              : null,
          requestFingerprint: fingerprint,
        );
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        await _writeEvent(event);
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          throw const _FishingWriteCancelled();
        }
        if (type == FishingEventType.pointChange) {
          _cancelSessionFixes(owner, sessionId);
          if (supplied?.point == null) {
            _pendingPointFixes[(owner: owner, session: sessionId, event: id)] =
                (epoch: captured, generation: generation, version: 1);
          }
        }
        return event;
      });
    } on _FishingWriteCancelled {
      return null;
    }
  }

  Future<FishingSessionEvent?> attachPointFix(
    String owner,
    String sessionId,
    String eventId, {
    required int baseVersion,
    required GridPoint point,
    required DateTime receivedAt,
  }) async {
    final key = (owner: owner, session: sessionId, event: eventId);
    final receipt = _pendingPointFixes[key];
    if (_closed ||
        receipt == null ||
        receipt.epoch != epoch() ||
        receipt.version != baseVersion) {
      return null;
    }
    final place = FishingEventPlace(point: point, source: 'device_grid');
    final time = receivedAt.toUtc();
    try {
      return await db.transaction(() async {
        if (_pendingPointFixes[key] != receipt ||
            receipt.epoch != epoch() ||
            receipt.generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        final session = await _sessionForEvents(owner, sessionId);
        if (session?.status != 'active') return null;
        final events = await _eventList(owner, sessionId);
        if (events == null) return null;
        final old = _latestPoint(events);
        if (old == null ||
            old.id != eventId ||
            old.version != baseVersion ||
            old.place.point != null ||
            time.isBefore(old.occurredAt) ||
            time.isAfter(clock().toUtc())) {
          return null;
        }
        final snapshot = await _pointSnapshot(owner, place.point, time);
        final next = old.revise(
          place: place,
          pointSnapshot: snapshot,
          pointReceivedAt: time,
        );
        if (_pendingPointFixes[key] != receipt ||
            receipt.epoch != epoch() ||
            receipt.generation != await _generation() ||
            !await _authorised(owner)) {
          return null;
        }
        await _writeEvent(next);
        if (_pendingPointFixes[key] != receipt ||
            receipt.epoch != epoch() ||
            receipt.generation != await _generation() ||
            !await _authorised(owner)) {
          throw const _FishingWriteCancelled();
        }
        _pendingPointFixes.remove(key);
        return next;
      });
    } on _FishingWriteCancelled {
      return null;
    }
  }

  /// Completed-session undo awaits its separate product decision.
  Future<bool> cancelEvent(
    String owner,
    String sessionId,
    String eventId, {
    required int baseVersion,
  }) async {
    if (_closed) return false;
    final captured = epoch();
    final generation = await _generation();
    if (captured != epoch() || !await _authorised(owner)) return false;
    try {
      return await db.transaction(() async {
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          return false;
        }
        final session = await _sessionForEvents(owner, sessionId);
        if (session?.status != 'active') return false;
        final row =
            await (db.select(db.fishingEvents)..where(
                  (r) =>
                      r.ownerId.equals(owner) &
                      r.sessionId.equals(sessionId) &
                      r.id.equals(eventId),
                ))
                .getSingleOrNull();
        if (row == null) return false;
        final old = _event(row);
        if (old == null || old.version != baseVersion) return false;
        if (old.deleted) return true;
        if (old.type == FishingEventType.catchMark) {
          final detailRow =
              await (db.select(db.catchDetails)..where(
                    (r) => r.ownerId.equals(owner) & r.eventId.equals(eventId),
                  ))
                  .getSingleOrNull();
          if (detailRow != null) {
            final detail = FishingCatchDetails.fromJson(
              catchObject(jsonDecode(detailRow.payload)),
            );
            final now = clock().toUtc();
            if (detail.ownerId != owner ||
                detail.eventId != eventId ||
                detail.sessionId != sessionId ||
                detail.version != detailRow.version ||
                detail.deleted != detailRow.deleted ||
                detail.createdAt != detailRow.createdAt ||
                detail.updatedAt != detailRow.updatedAt ||
                now.isBefore(detail.updatedAt)) {
              return false;
            }
            final data = detail.toJson()
              ..['version'] = detail.version + 1
              ..['deleted'] = true
              ..['updated_at'] = now.toIso8601String();
            await (db.update(db.catchDetails)..where(
                  (r) => r.ownerId.equals(owner) & r.eventId.equals(eventId),
                ))
                .write(
                  CatchDetailsCompanion(
                    version: Value(detail.version + 1),
                    deleted: const Value(true),
                    updatedAt: Value(now),
                    payload: Value(jsonEncode(data)),
                  ),
                );
          }
          await (db.delete(db.catchPhotoLinks)..where(
                (r) => r.ownerId.equals(owner) & r.eventId.equals(eventId),
              ))
              .go();
        }
        await _writeEvent(old.revise(deleted: true));
        if (captured != epoch() ||
            generation != await _generation() ||
            !await _authorised(owner)) {
          throw const _FishingWriteCancelled();
        }
        cancelPointFix(owner, sessionId, eventId);
        return true;
      });
    } on _FishingWriteCancelled {
      return false;
    }
  }

  Future<void> _writeEvent(FishingSessionEvent event) async {
    await db
        .into(db.fishingEvents)
        .insertOnConflictUpdate(
          FishingEventsCompanion.insert(
            ownerId: event.ownerId,
            id: event.id,
            sessionId: event.sessionId,
            version: event.version,
            localOrdinal: event.localOrdinal,
            type: event.type.wire,
            deleted: event.deleted,
            occurredAt: event.occurredAt,
            payload: jsonEncode(event.toJson()),
          ),
        );
    await FishingSyncStore(db)
        .event(event.ownerId, event.id, mutationAt: clock().toUtc());
  }
}
