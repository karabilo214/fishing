import 'package:fishtactix/features/catches/domain/catch_details.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_auto_completion.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_event.dart';
import 'package:fishtactix/features/fishing_session/domain/fishing_session.dart';

/// Recording completeness has not been confirmed by the fisher.
enum FishingSummaryCompleteness { unknown }

class FishingCatchSummaryRecord {
  const new({required this.event, this.details});
  final FishingSessionEvent event;
  final FishingCatchDetails? details;
  String get eventId => event.id;
  int? get detailVersion => details?.version;
  int? get quantity => details?.input.quantity;
  CatchOutcomes? get outcomes => details?.input.outcomes;
  DateTime? get caughtAt => details?.input.caughtAt;
  bool get lateEntry => event.lateEntry;
  List<String> get photoIds => details?.input.photoIds ?? const [];
  List<CatchPhotoBinding> get photoBindings =>
      details?.photoBindings ?? const [];
  List<Map<String, Object?>> get tackleSnapshots =>
      details?.tackleSnapshots ?? const [];
}

class CatchGroupWeight {
  const new({
    required this.eventId,
    required this.detailVersion,
    required this.weightKg,
  });
  final String eventId;
  final int detailVersion;
  final double weightKg;
}

class CatchIndividualRecord {
  const new({
    required this.eventId,
    required this.detailVersion,
    required this.actual,
  });
  final String eventId;
  final int detailVersion;
  final CatchIndividualActual actual;
}

class CatchAiRecord {
  const new({
    required this.eventId,
    required this.detailVersion,
    required this.snapshot,
  });
  final String eventId;
  final int detailVersion;
  final CatchAiSnapshot snapshot;
}

/// A factual local view, never an estimate of physical catch or fishing effort.
class FishingSessionSummary {
  new({
    required this.session,
    required List<FishingSessionEvent> events,
    required Map<String, FishingCatchDetails> details,
    this.completionEvidence,
    this.completionEvidenceUnavailable = false,
  }) : events = List.unmodifiable(events.where((event) => !event.deleted)),
       records = List.unmodifiable([
         for (final event in events)
           if (!event.deleted && event.type == FishingEventType.catchMark)
             FishingCatchSummaryRecord(
               event: event,
               details: details[event.id],
             ),
       ]) {
    if (events.any(
          (event) =>
              event.ownerId != session.ownerId || event.sessionId != session.id,
        ) ||
        details.entries.any(
          (entry) =>
              entry.key != entry.value.eventId ||
              entry.value.ownerId != session.ownerId ||
              entry.value.sessionId != session.id ||
              entry.value.deleted,
        )) {
      throw const FormatException('Inconsistent fishing summary source.');
    }
    if (session.status != 'completed') {
      throw const FormatException('A completed session is required.');
    }
  }
  final FishingSession session;
  final FishingAutoCompletionEvidence? completionEvidence;
  final bool completionEvidenceUnavailable;
  final List<FishingSessionEvent> events;
  final List<FishingCatchSummaryRecord> records;
  int get sessionVersion => session.version;
  FishingSummaryCompleteness get completeness =>
      FishingSummaryCompleteness.unknown;
  int? get durationSeconds => session.durationSeconds;
  int get directBiteMarks =>
      events.where((e) => e.type == FishingEventType.bite).length;
  int get catchMarks => records.length;
  int get biteMarks => directBiteMarks + catchMarks;
  int get lateCatchMarks => records.where((record) => record.lateEntry).length;
  int get baitChangeMarks =>
      events.where((e) => e.type == FishingEventType.baitChange).length;
  int get pointChangeMarks =>
      events.where((e) => e.type == FishingEventType.pointChange).length;

  /// Only the subtotal of explicitly entered card quantities, not total fish.
  int get knownQuantitySum =>
      records.fold(0, (sum, row) => sum + (row.quantity ?? 0));
  int get unknownQuantityCatchCount =>
      records.where((r) => r.quantity == null).length;
  int get missingOutcomesCatchCount =>
      records.where((r) => r.outcomes == null).length;
  CatchOutcomes? get explicitOutcomes {
    final known = records.map((r) => r.outcomes).nonNulls.toList();
    if (known.isEmpty) return null;
    return CatchOutcomes(
      retained: known.fold(0, (sum, r) => sum + r.retained),
      released: known.fold(0, (sum, r) => sum + r.released),
      unknown: known.fold(0, (sum, r) => sum + r.unknown),
    );
  }

  List<CatchGroupWeight> get groupWeights => List.unmodifiable([
    for (final row in records)
      if (row.details?.input.groupTotalWeightKg case final double weight)
        CatchGroupWeight(
          eventId: row.eventId,
          detailVersion: row.detailVersion!,
          weightKg: weight,
        ),
  ]);
  List<CatchIndividualRecord> get individualActuals => List.unmodifiable([
    for (final row in records)
      for (final actual
          in row.details?.input.individuals ?? <CatchIndividualActual>[])
        CatchIndividualRecord(
          eventId: row.eventId,
          detailVersion: row.detailVersion!,
          actual: actual,
        ),
  ]);
  List<CatchAiRecord> get aiSnapshots => List.unmodifiable([
    for (final row in records)
      if (row.details?.aiSnapshot case final CatchAiSnapshot snapshot)
        CatchAiRecord(
          eventId: row.eventId,
          detailVersion: row.detailVersion!,
          snapshot: snapshot,
        ),
  ]);
  List<String> get photoIds =>
      List.unmodifiable({for (final row in records) ...row.photoIds});

  /// Personalization proxy; never changes recorded catch or advice feedback.
  /// Local catch links count even when the image has not been uploaded.
  bool get negativeExperience => photoIds.isEmpty;

  List<Map<String, Object?>> get tackleSnapshots =>
      List.unmodifiable([for (final row in records) ...row.tackleSnapshots]);
}
