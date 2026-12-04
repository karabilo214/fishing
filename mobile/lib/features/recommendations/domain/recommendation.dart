import 'dart:convert';

import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation_feedback.dart'
    show feedbackIds;
import 'package:flutter/foundation.dart' show immutable;

abstract interface class RecommendationContext {
  String get userId;
  String get key;
  Map<String, Object?> get query;
}

abstract interface class RecommendationResult {
  DateTime? get effectiveUntil;
}

/// A day in the phone's explicitly identified time zone, never inferred from
/// GPS.
@immutable
class RecommendationScope implements RecommendationContext {
  const new({
    required this.userId,
    required this.waterbodyId,
    required this.date,
    required this.timezone,
    required this.language,
    this.selectedPoint,
  });

  @override
  final String userId;
  final String waterbodyId;
  final String date;
  final String timezone;
  final String language;
  final RiverSection? selectedPoint;

  @override
  String get key => jsonEncode([
    waterbodyId,
    date,
    timezone,
    language,
    if (selectedPoint != null) selectedPoint!.latitude,
    if (selectedPoint != null) selectedPoint!.longitude,
  ]);
  @override
  Map<String, Object?> get query => {
    'waterbody_id': waterbodyId,
    'date': date,
    'timezone': timezone,
    'language': language,
    if (selectedPoint != null)
      'selected_point': {
        'latitude': selectedPoint!.latitude,
        'longitude': selectedPoint!.longitude,
      },
  };

  @override
  bool operator ==(Object other) =>
      other is RecommendationScope &&
      other.userId == userId &&
      other.key == key;
  @override
  int get hashCode => Object.hash(userId, key);

  static String day(DateTime time) =>
      '${time.year.toString().padLeft(4, '0')}-'
      '${time.month.toString().padLeft(2, '0')}-'
      '${time.day.toString().padLeft(2, '0')}';
}

class RecommendationAdvice {
  const new({
    required this.title,
    required this.reason,
    required this.warnings,
    required this.confidence,
    this.feedbackId,
  });
  final String? feedbackId;
  final String title;
  final String reason;
  final List<String> warnings;
  final double? confidence;
}

/// The delivery wrapper is trusted only after type/range checks, not a
/// quality claim.
class RecommendationAnswer implements RecommendationResult {
  const new({
    required this.advice,
    required this.status,
    required this.dataQuality,
    required this.missingData,
    required this.warnings,
    required this.regulations,
    required this.checkedAt,
    required this.effectiveUntil,
  });

  factory fromJson(
    Map<String, Object?> json, {
    String taskType = 'DAILY_RECOMMENDATION',
  }) {
    final raw = json['recommendation'];
    if (raw is! Map<String, Object?>) _invalid();
    final status = raw['status'];
    final quality = raw['data_quality'];
    final regulations = json['regulations'];
    if (!const ['ok', 'partial', 'unavailable'].contains(status) ||
        !const ['complete', 'partial', 'insufficient'].contains(quality) ||
        !const ['allowed', 'prohibited', 'unknown'].contains(regulations) ||
        raw['schema_version'] != 'ai-output/v2' ||
        raw['task_type'] != taskType) {
      _invalid();
    }
    final items = raw['recommendations'];
    if (items is! List<Object?> || items.length > 100) _invalid();
    final ids = feedbackIds(json, items.length);
    final advice = <RecommendationAdvice>[];
    for (final item in items) {
      if (item is! Map<String, Object?>) _invalid();
      final confidence = item['confidence'];
      if (confidence != null &&
          (confidence is! num ||
              !confidence.isFinite ||
              confidence < 0 ||
              confidence > 1)) {
        _invalid();
      }
      advice.add(
        RecommendationAdvice(
          feedbackId: ids[advice.length],
          title: _text(item['title']),
          reason: _text(item['reason']),
          warnings: _strings(item['warnings']),
          confidence: (confidence as num?)?.toDouble(),
        ),
      );
    }
    if ((status == 'unavailable' || regulations == 'prohibited') &&
        advice.isNotEmpty) {
      _invalid();
    }
    final missing = _strings(raw['missing_data']);
    if (missing.isNotEmpty && (status == 'ok' || quality == 'complete')) {
      _invalid();
    }
    // Older servers without the effective cache bound do not imply confirmed
    // freshness.
    final until = json['cache_valid_until'];
    return RecommendationAnswer(
      advice: List.unmodifiable(advice),
      status: status! as String,
      dataQuality: quality! as String,
      missingData: missing,
      warnings: _strings(json['warnings']),
      regulations: regulations! as String,
      checkedAt: _instant(json['checked_at']),
      effectiveUntil: until == null ? null : _instant(until),
    );
  }

  final List<RecommendationAdvice> advice;
  final String status;
  final String dataQuality;
  final List<String> missingData;
  final List<String> warnings;
  final String regulations;
  final DateTime checkedAt;
  @override
  final DateTime? effectiveUntil;

  static Never _invalid() =>
      throw const FormatException('Invalid recommendation response.');
  static String _text(Object? value) =>
      value is String && value.trim().isNotEmpty ? value : _invalid();
  static List<String> _strings(Object? value) {
    if (value is! List<Object?> || value.any((item) => item is! String)) {
      _invalid();
    }
    return List.unmodifiable(value.cast<String>());
  }

  static DateTime _instant(Object? value) {
    if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
      _invalid();
    }
    return DateTime.tryParse(value)?.toUtc() ?? _invalid();
  }
}

class SavedRecommendation<T extends RecommendationResult> {
  const new({
    required this.answer,
    required this.confirmedCurrent,
    required this.checkedAt,
  });
  final T? answer;
  final bool confirmedCurrent;
  final DateTime? checkedAt;

  bool isCurrent(DateTime now) =>
      confirmedCurrent && (answer?.effectiveUntil?.isAfter(now) ?? false);
}
