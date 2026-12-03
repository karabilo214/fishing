import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/catches/domain/catch_details.dart';

/// Sensor coordinates remain in RAM; this object has no serialization method.
class AutoFishingFix {
  const new({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.observedAt,
    required this.receivedAt,
    this.isMocked = false,
  });
  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime observedAt;
  final DateTime receivedAt;
  final bool isMocked;
  bool get valid =>
      !isMocked &&
      latitude.isFinite &&
      longitude.isFinite &&
      accuracyM.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180 &&
      accuracyM > 0 &&
      observedAt.isUtc &&
      receivedAt.isUtc;
}

enum FishingAutoStatus { unavailable, inside, waiting, completed }

class FishingAutoObservation {
  const new(this.status, {this.reason, this.candidateAt, this.evidence});
  final FishingAutoStatus status;
  final String? reason;
  final DateTime? candidateAt;
  final FishingAutoCompletionEvidence? evidence;
}

class FishingAutoCompletionEvidence {
  new(Map<String, Object?> data) : data = Map.unmodifiable(data) {
    if (data['schema_version'] != 'fishing-auto-completion/v1' ||
        data['origin'] != 'auto_distance' ||
        data['owner_id'] is! String ||
        data['session_id'] is! String ||
        data['revision'] is! String ||
        data['geometry_sha256'] is! String ||
        data['source_id'] is! String ||
        data['source_record'] is! String ||
        data['waterbody_id'] is! String ||
        data['basis'] != 'mapped_source_contour') {
      throw const FormatException('Invalid completion evidence.');
    }
    const fields = {
      'schema_version',
      'origin',
      'owner_id',
      'session_id',
      'version',
      'run_id',
      'waterbody_id',
      'kind',
      'basis',
      'candidate_at',
      'observed_at',
      'received_at',
      'revision',
      'geometry_sha256',
      'source_id',
      'source_record',
      'distance_m',
      'accuracy_m',
      'threshold_m',
      'detected_at',
      'waiting_seconds',
    };
    if (data.keys.toSet().difference(fields).isNotEmpty ||
        fields.difference(data.keys.toSet()).isNotEmpty) {
      throw const FormatException('Invalid completion fields.');
    }
    final uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    final sha = RegExp(r'^[0-9a-f]{64}$');
    if ((ownerId != 'guest' && !uuid.hasMatch(ownerId)) ||
        !uuid.hasMatch(sessionId) ||
        data['run_id'] is! String ||
        !uuid.hasMatch(data['run_id']! as String) ||
        data['version'] is! int ||
        (data['version']! as int) < 1 ||
        !sha.hasMatch(revision) ||
        !sha.hasMatch(data['geometry_sha256']! as String) ||
        !uuid.hasMatch(data['waterbody_id']! as String) ||
        sourceId.isEmpty ||
        (data['source_record']! as String).isEmpty) {
      throw const FormatException('Invalid completion identity.');
    }
    final start = candidateAt;
    final end = detectedAt;
    if (end.isBefore(start)) {
      throw const FormatException('Invalid completion times.');
    }
    for (final key in ['distance_m', 'accuracy_m', 'threshold_m']) {
      final number = data[key];
      if (number is! num || !number.isFinite || number < 0) {
        throw const FormatException('Invalid completion distance.');
      }
    }
    if (accuracyM <= 0) {
      throw const FormatException('Unknown completion accuracy.');
    }
    final threshold = switch (data['kind']) {
      'lake' || 'reservoir' || 'regulated_lake' => 1000,
      'river' => 2000,
      'sea' || 'ocean' => 5000,
      _ => null,
    };
    if (threshold == null ||
        data['threshold_m'] != threshold ||
        distanceM - accuracyM <= threshold) {
      throw const FormatException('Invalid completion kind.');
    }
    final expectedRevision = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              data['waterbody_id'],
              data['kind'],
              sourceId,
              data['source_record'],
              data['geometry_sha256'],
            ]),
          ),
        )
        .toString();
    if (revision != expectedRevision) {
      throw const FormatException('Invalid completion provenance.');
    }
    if (data['waiting_seconds'] != 1800) {
      throw const FormatException('Invalid completion wait.');
    }
    catchInstant(data['observed_at']);
    final received = catchInstant(data['received_at']);
    if (received.isAfter(end) ||
        catchInstant(data['observed_at']).isAfter(received)) {
      throw const FormatException('Invalid completion observation.');
    }
  }
  final Map<String, Object?> data;
  String get ownerId => data['owner_id']! as String;
  String get sessionId => data['session_id']! as String;
  String get revision => data['revision']! as String;
  String get sourceId => data['source_id']! as String;
  DateTime get candidateAt => catchInstant(data['candidate_at']);
  DateTime get detectedAt => catchInstant(data['detected_at']);
  double get distanceM => (data['distance_m']! as num).toDouble();
  double get accuracyM => (data['accuracy_m']! as num).toDouble();
}
