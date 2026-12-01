/// Official weather warnings (`GET /weather/alerts`) as stored locally.
/// Shown as issued: the level, severity and texts are never recomputed.
library;

/// Colour level of the common European warning scale.
enum AlertLevel {
  yellow,
  orange,
  red;

  static AlertLevel? fromCode(String? code) => switch (code) {
    'yellow' => yellow,
    'orange' => orange,
    'red' => red,
    _ => null,
  };
}

/// Official texts of a warning in one language.
class AlertTexts {
  const new({
    this.headline,
    this.description,
    this.consequences,
    this.instruction,
  });

  factory fromJson(Map<String, Object?> json) => AlertTexts(
    headline: json['headline'] as String?,
    description: json['description'] as String?,
    consequences: json['consequences'] as String?,
    instruction: json['instruction'] as String?,
  );

  final String? headline;
  final String? description;
  final String? consequences;
  final String? instruction;
}

class WeatherAlertItem {
  const new({
    required this.id,
    required this.severity,
    required this.level,
    required this.eventName,
    required this.onset,
    required this.expires,
    required this.areaDescription,
    required this.texts,
    required this.attribution,
  });

  factory fromJson(Map<String, Object?> json) {
    final texts = json['texts'];
    return WeatherAlertItem(
      id: '${json['provider']}/${json['source_id']}',
      severity: json['severity']! as String,
      level: AlertLevel.fromCode(json['level'] as String?),
      eventName: json['event_name'] as String?,
      onset: _time(json['onset']),
      expires: _time(json['expires']),
      areaDescription: json['area_description'] as String?,
      texts: {
        if (texts is Map<String, Object?>)
          for (final entry in texts.entries)
            if (entry.value is Map<String, Object?>)
              entry.key: AlertTexts.fromJson(
                entry.value! as Map<String, Object?>,
              ),
      },
      attribution: json['attribution']! as String,
    );
  }

  final String id;

  /// CAP severity: minor, moderate, severe, extreme or unknown.
  final String severity;
  final AlertLevel? level;
  final String? eventName;
  final DateTime? onset;
  final DateTime? expires;
  final String? areaDescription;

  /// Language code (ISO 639-1) => official texts.
  final Map<String, AlertTexts> texts;
  final String attribution;

  /// Texts in [language], else English, else whatever the service issued.
  AlertTexts textsFor(String language) =>
      texts[language] ??
      texts['en'] ??
      (texts.isEmpty ? const AlertTexts() : texts.values.first);

  bool activeAt(DateTime now) {
    final end = expires;
    return end == null || end.isAfter(now);
  }
}

/// Warnings at the weather point and the services responsible for it.
class AlertsFacts {
  const new({required this.alerts, required this.coveredBy});

  factory fromJson(Map<String, Object?> json) {
    final data = json['data'];
    final meta = json['meta'];
    final covered = meta is Map<String, Object?> ? meta['covered_by'] : null;
    return AlertsFacts(
      alerts: [
        if (data is List<Object?>)
          for (final item in data)
            if (item is Map<String, Object?>) WeatherAlertItem.fromJson(item),
      ],
      coveredBy: [
        if (covered is List<Object?>)
          for (final item in covered)
            if (item is Map<String, Object?>) item['attribution']! as String,
      ],
    );
  }

  final List<WeatherAlertItem> alerts;

  /// Attribution of every warning service responsible for the point. Empty:
  /// nobody issues warnings here, so "no warnings" must not be claimed.
  final List<String> coveredBy;

  bool get covered => coveredBy.isNotEmpty;

  /// Warnings that have not ended, in the server's order (most severe first).
  List<WeatherAlertItem> activeAt(DateTime now) => [
    for (final alert in alerts)
      if (alert.activeAt(now)) alert,
  ];
}

DateTime? _time(Object? value) =>
    value is String ? DateTime.parse(value) : null;
