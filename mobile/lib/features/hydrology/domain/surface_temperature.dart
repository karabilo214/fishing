/// A daily model estimate, explicitly separate from a water measurement.
class SurfaceTemperature {
  const new(this.json, this.fetchedAt);

  factory fromJson(Map<String, Object?> json, DateTime fetchedAt) {
    if (json['schema'] != 'surface-temperature/v1' ||
        json['layer'] != 'surface_mixed' ||
        json['method'] != 'modelled' ||
        json['experimental'] != true ||
        json['date'] is! String ||
        json['model_version'] is! String) {
      throw const FormatException('Unsupported water temperature estimate');
    }
    final parsedDay = DateTime.parse('${json['date']}T00:00:00Z');
    if (parsedDay.toIso8601String().substring(0, 10) != json['date']) {
      throw const FormatException('Invalid water temperature date');
    }
    final rawValue = json['temperature_k'];
    if (rawValue != null && rawValue is! num) {
      throw const FormatException('Invalid water temperature value');
    }
    final value = (rawValue as num?)?.toDouble();
    if (value != null &&
        (!value.isFinite || value < 273.15 || value > 313.15)) {
      throw const FormatException('Invalid water temperature estimate');
    }
    final freezing = json.containsKey('freezing_possible')
        ? json['freezing_possible']
        : false;
    if (freezing is! bool ||
        freezing &&
            (value != null || json['reason'] != 'outside_open_water_domain')) {
      throw const FormatException('Invalid freezing assessment');
    }
    final range = json['range_k'];
    if (value != null) {
      if (range is! Map<String, Object?> ||
          range['lower'] is! num ||
          range['upper'] is! num) {
        throw const FormatException('Water temperature range missing');
      }
      final lower = (range['lower']! as num).toDouble();
      final upper = (range['upper']! as num).toDouble();
      if (!lower.isFinite ||
          !upper.isFinite ||
          lower < 273.15 ||
          upper > 313.15 ||
          lower > value ||
          upper < value ||
          json['reason'] != null) {
        throw const FormatException('Invalid water temperature range');
      }
    }
    return SurfaceTemperature(Map.unmodifiable(json), fetchedAt);
  }

  final Map<String, Object?> json;
  final DateTime fetchedAt;

  String get sourceCredits => json['model_kind'] == 'river_weather_response'
      ? 'NASA POWER · USGS · SYKE'
      : 'NASA POWER · SYKE';

  double? get temperatureK => (json['temperature_k'] as num?)?.toDouble();
  String get date => json['date']! as String;
  String get modelVersion => json['model_version']! as String;
  double? get lowerK =>
      ((json['range_k'] as Map<String, Object?>?)?['lower'] as num?)
          ?.toDouble();
  double? get upperK =>
      ((json['range_k'] as Map<String, Object?>?)?['upper'] as num?)
          ?.toDouble();

  /// Daily forecasts expire at the next UTC day; an old cache is not current.
  bool isCurrent(DateTime now) =>
      date == now.toUtc().toIso8601String().substring(0, 10) &&
      fetchedAt.toUtc().isBefore(now.toUtc().add(const Duration(minutes: 5)));

  bool get needsFreezingMetadata =>
      !json.containsKey('freezing_possible') &&
      json['reason'] == 'outside_open_water_domain';

  bool freezingPossibleAt(DateTime now) =>
      isCurrent(now) && json['freezing_possible'] == true;

  double? valueAt(DateTime now) => isCurrent(now) ? temperatureK : null;

  Map<String, Object?> get provenance => {
    'source': 'water_temperature_model',
    'unit': 'K',
    ...json,
  };
}
