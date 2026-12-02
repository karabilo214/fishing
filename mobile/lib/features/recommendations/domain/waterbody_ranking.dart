import 'dart:convert';

import 'package:fishtactix/features/home/domain/suggested_waterbody.dart';
import 'package:fishtactix/features/recommendations/domain/recommendation.dart';
import 'package:flutter/foundation.dart' show immutable;

@immutable
class WaterbodyRankingScope implements RecommendationContext {
  new({
    required this.userId,
    required Iterable<String> waterbodyIds,
    required this.date,
    required this.timezone,
    required this.language,
  }) : waterbodyIds = List.unmodifiable(waterbodyIds.toSet().toList()..sort());
  @override
  final String userId;
  final List<String> waterbodyIds;
  final String date;
  final String timezone;
  final String language;
  @override
  String get key =>
      jsonEncode(['ranking/v1', waterbodyIds, date, timezone, language]);
  @override
  Map<String, Object?> get query => {
    'waterbody_ids': waterbodyIds,
    'date': date,
    'timezone': timezone,
    'language': language,
  };
  @override
  bool operator ==(Object other) =>
      other is WaterbodyRankingScope &&
      userId == other.userId &&
      key == other.key;
  @override
  int get hashCode => Object.hash(userId, key);
}

class RankedWaterbody {
  const new({
    required this.waterbodyId,
    required this.title,
    required this.reason,
    required this.confidence,
    required this.warnings,
    required this.regulations,
  });
  final String waterbodyId;
  final String? title;
  final String reason;
  final double? confidence;
  final List<String> warnings;
  final String regulations;
}

/// Preserves the checked server order; never turns confidence into a score.
class WaterbodyRanking implements RecommendationResult {
  const new({
    required this.ranking,
    required this.excluded,
    required this.status,
    required this.dataQuality,
    required this.missingData,
    required this.credits,
    required this.checkedAt,
    required this.effectiveUntil,
  });

  factory fromJson(WaterbodyRankingScope scope, Map<String, Object?> json) {
    final status = json['status'];
    final quality = json['data_quality'];
    if (!const ['ok', 'partial', 'unavailable'].contains(status) ||
        !const ['complete', 'partial', 'insufficient'].contains(quality)) {
      _invalid();
    }
    final seen = <String>{};
    List<RankedWaterbody> entries(String field) {
      final raw = json[field];
      if (raw is! List<Object?> || raw.length > 64) _invalid();
      return List.unmodifiable(
        raw.map((item) {
          if (item is! Map<String, Object?>) _invalid();
          final id = _text(item['waterbody_id']);
          final regulations = item['regulations'];
          if (!scope.waterbodyIds.contains(id) ||
              !seen.add(id) ||
              !const [
                'allowed',
                'unknown',
                'prohibited',
              ].contains(regulations) ||
              (field == 'ranking' && regulations == 'prohibited')) {
            _invalid();
          }
          final confidence = item['confidence'];
          if (confidence != null &&
              (confidence is! num ||
                  !confidence.isFinite ||
                  confidence < 0 ||
                  confidence > 1)) {
            _invalid();
          }
          return RankedWaterbody(
            waterbodyId: id,
            title: field == 'ranking' ? _text(item['title']) : null,
            reason: _text(item['reason']),
            confidence: (confidence as num?)?.toDouble(),
            warnings: field == 'ranking'
                ? _strings(item['warnings'])
                : const [],
            regulations: regulations! as String,
          );
        }),
      );
    }

    final ranking = entries('ranking');
    final excluded = entries('excluded');
    final missing = _strings(json['missing_data']);
    if (seen.length != scope.waterbodyIds.length ||
        (status == 'unavailable') != ranking.isEmpty ||
        (missing.isNotEmpty && (status == 'ok' || quality == 'complete'))) {
      _invalid();
    }
    final sources = json['sources'];
    if (sources is! List<Object?>) _invalid();
    final credits = <String>{};
    for (final source in sources) {
      if (source is! Map<String, Object?>) _invalid();
      final attribution = source['attribution'];
      final licence = source['licence'];
      if (attribution != null && attribution is! String ||
          licence != null && licence is! String) {
        _invalid();
      }
      final text = [
        if (attribution is String && attribution.isNotEmpty) attribution,
        if (licence is String && licence.isNotEmpty) licence,
      ].join(' · ');
      if (text.isNotEmpty) credits.add(text);
    }
    final until = json['valid_until'];
    return WaterbodyRanking(
      ranking: ranking,
      excluded: excluded,
      status: status! as String,
      dataQuality: quality! as String,
      missingData: missing,
      credits: List.unmodifiable(credits),
      checkedAt: _instant(json['checked_at']),
      effectiveUntil: until == null ? null : _instant(until),
    );
  }

  final List<RankedWaterbody> ranking;
  final List<RankedWaterbody> excluded;
  final String status;
  final String dataQuality;
  final List<String> missingData;
  final List<String> credits;
  final DateTime checkedAt;
  @override
  final DateTime? effectiveUntil;

  /// Exclusions stay available in the explanation, not among recommended cards.
  List<SuggestedWaterbody> order(List<SuggestedWaterbody> candidates) {
    final byId = {for (final waterbody in candidates) waterbody.id: waterbody};
    if (byId.length != ranking.length + excluded.length ||
        [
          ...ranking,
          ...excluded,
        ].any((entry) => !byId.containsKey(entry.waterbodyId))) {
      return candidates;
    }
    return [for (final entry in ranking) byId[entry.waterbodyId]!];
  }

  static Never _invalid() =>
      throw const FormatException('Invalid waterbody ranking.');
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
