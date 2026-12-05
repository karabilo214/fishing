import 'dart:convert';
import 'dart:io';

import 'package:fishtactix/features/bite_index/domain/activity_inputs.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_bundle.dart';
import 'package:fishtactix/features/bite_index/domain/thermal_layers.dart';
import 'package:fishtactix/features/fishing_experience/domain/experience_events.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_model.dart';
import 'package:fishtactix/features/hydrology/domain/surface_temperature.dart';
import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

typedef JsonObject = Map<String, Object?>;
typedef ApiField = (String, List<String>);

JsonObject _object(Object? value) => value! as JsonObject;
JsonObject? _asObject(Object? value) => value is JsonObject ? value : null;

bool _inContract(JsonObject schemas, JsonObject schema, List<String> path) {
  if (path.isEmpty) return true;
  if (schema[r'$ref'] case final String reference) {
    return _inContract(
      schemas,
      _object(schemas[reference.split('/').last]),
      path,
    );
  }
  final child = _asObject(_asObject(schema['properties'])?[path.first]);
  if (child != null && _inContract(schemas, child, path.skip(1).toList())) {
    return true;
  }
  return ['anyOf', 'oneOf', 'allOf'].any(
    (key) => (schema[key] as List<Object?>? ?? const [])
        .whereType<JsonObject>()
        .any((variant) => _inContract(schemas, variant, path)),
  );
}

Set<String> _biologicalFields(Object? raw) {
  if (raw is! JsonObject) return const {};
  return {
    if (raw['field'] case final String field) field,
    ...?(_asStrings(raw['fields'])),
    for (final child in raw['components'] as List<Object?>? ?? const [])
      ..._biologicalFields(child),
  };
}

Iterable<String>? _asStrings(Object? value) =>
    value is List<Object?> ? value.whereType<String>() : null;

void main() {
  final mobile = Platform.script.resolve('../');
  String read(String path) =>
      File.fromUri(mobile.resolve(path)).readAsStringSync();
  final schemas = _object(
    _object(jsonDecode(read('../backend/openapi.json')))['components'],
  );
  final definitions = _object(schemas['schemas']);
  final experience = FishingExperienceEngine(
    read('assets/models/fishing_experience.json'),
  );
  final bundle = HybridBundle.runtime(
    read('assets/models/activity_runtime.json'),
    experience: experience,
  );
  final names = anglingSpecies(AnglingWater.freshwater);
  final models = [for (final name in names) bundle.modelFor(name)!];

  final apiFields = <String, ApiField>{
    'air_temperature': ('WeatherHourResource', ['air_temperature_k']),
    'sea_level_pressure': ('WeatherHourResource', ['sea_level_pressure_pa']),
    'wind_speed': ('WeatherHourResource', ['wind_speed_m_s']),
    'wind_gust': ('WeatherHourResource', ['wind_gust_m_s']),
    'wind_direction_deg': ('WeatherHourResource', ['wind_direction_deg']),
    'relative_humidity': ('WeatherHourResource', ['relative_humidity']),
    'cloud_cover': ('WeatherHourResource', ['cloud_cover']),
    'thunder_probability': ('WeatherHourResource', ['thunder_probability']),
    'precipitation': ('WeatherHourResource', ['precipitation_next_hour_m']),
    'reported_weather_label': ('WeatherHourResource', ['symbol']),
    for (final hours in [3, 6, 12, 24, 48])
      'pressure_change_${hours}h': (
        'ForecastResource',
        ['pressure_change_pa', '${hours}h'],
      ),
    'water_temperature': ('SurfaceTemperatureResource', ['temperature_k']),
    'water_temperature_profile': (
      'SurfaceTemperatureResource',
      ['temperature_profile'],
    ),
    'solar_radiation': ('WeatherHourResource', ['solar_radiation_w_m2']),
    'dissolved_oxygen': (
      'SurfaceTemperatureResource',
      ['dissolved_oxygen_kg_m3'],
    ),
    'water_level_change': (
      'SurfaceTemperatureResource',
      ['water_level_change_m'],
    ),
    'current_class': ('SurfaceTemperatureResource', ['current_class']),
    'waterbody_mean_depth_m': (
      'WaterbodyDepthsResource',
      ['mean_depth', 'value_m'],
    ),
    'working_depth_m': ('TackleResource', ['working_depth_m']),
  };
  bool available(ApiField field) =>
      _inContract(definitions, _object(definitions[field.$1]), field.$2);

  final now = DateTime.utc(2026, 7, 1, 3, 30);
  final hour = DateTime.utc(2026, 7, 1, 3);
  final hourValues = <String, double>{
    'air_temperature_k': 297.15,
    'sea_level_pressure_pa': 102600,
    'wind_speed_m_s': 5,
    'wind_gust_m_s': 9,
    'wind_direction_deg': 260,
    'relative_humidity': .78,
    'cloud_cover': .63,
    'thunder_probability': .12,
    'precipitation_next_hour_m': .0015,
  };
  final forecast = ForecastFacts.fromJson({
    'updated_at': hour.toIso8601String(),
    'provider': {'attribution': 'fixture'},
    'current': {
      'time': hour.toIso8601String(),
      for (final entry in hourValues.entries)
        if (available(('WeatherHourResource', [entry.key])))
          entry.key: entry.value,
    },
    'pressure_change_pa': {
      for (final hours in [3, 6, 12, 24, 48])
        if (available((
          'ForecastResource',
          ['pressure_change_pa', '${hours}h'],
        )))
          '${hours}h': 120.0 * hours,
    },
  });
  final temperature = SurfaceTemperature.fromJson({
    'schema': 'surface-temperature/v1',
    'date': '2026-07-01',
    'layer': 'surface_mixed',
    'method': 'modelled',
    'experimental': true,
    'model_version': 'fixture',
    'temperature_k': available(apiFields['water_temperature']!) ? 297.15 : null,
    'range_k': {'lower': 293.15, 'upper': 300.15},
  }, now);
  final depths = WaterbodyDepths.fromJson({
    'mode': 'B',
    'mean_depth': {
      'status': 'modelled',
      if (available(apiFields['waterbody_mean_depth_m']!)) 'value_m': 7,
    },
    'zones': <String, Object?>{},
  });
  final history = ExperienceEvents.derive(
    now: now,
    policy: _object(experience.json['engineering_thresholds']),
    rows: [
      for (var i = 0; i <= 100; i++)
        {
          'end': hour.subtract(Duration(hours: i)).toIso8601String(),
          'duration_seconds': 3600,
          'source_ids': ['fixture'],
          'precipitation_m': i < 25 ? .0015 : 0,
          'air_temperature_k': i < 25 ? 294.15 : 304.15,
          'water_temperature_k': i <= 24 ? 292.15 + .2 * i : 297.15,
        },
    ],
  );
  final facts = activityForecastInputs(
    now,
    latitude: 61,
    longitude: 24,
    forecast: forecast,
    waterTemperatureK: temperature.valueAt(now),
    waterTemperatureLayer: temperature.json['layer'] as String?,
    meanDepthM: depths.meanDepthM,
    workingDepth: (minM: 2, maxM: 4),
    historyFacts: _object(history['facts']),
  );

  final routes = <String, Set<String>>{};
  void route(String field, String name) => (routes[field] ??= {}).add(name);
  for (final model in models) {
    final config = model.json;
    final encoder = _object(config['encoder']);
    final numeric = _asStrings(encoder['numeric'])!.toSet();
    for (final field in [
      ...numeric,
      ..._object(encoder['categories']).keys,
      ..._object(encoder['collections']).keys,
    ]) {
      route(field, 'нейросеть');
    }
    final coefficients = _asStrings(config['biology_names'])!.toSet();
    for (final entry in _object(config['biology_definitions']).entries) {
      final trained =
          config['biology_coefficients'] != null &&
          coefficients.contains(entry.key);
      final encoded =
          config['use_biological_features'] == true &&
          numeric.contains('bio_${entry.key}');
      for (final field in _biologicalFields(entry.value)) {
        route(field, trained || encoded ? 'обученная биология' : 'диагностика');
      }
    }
  }
  for (final rule in experience.rules) {
    if (rule['status'] != 'experimental_expert_rule') continue;
    for (final raw in rule['conditions']! as List<Object?>) {
      final field = _object(raw)['field']! as String;
      route(field, 'экспертное правило');
      if (field == 'diel_phase') {
        route('verified_solar_phase', 'экспертное правило');
      }
      if (field == 'water_temperature_k') {
        route('water_temperature', 'экспертное правило');
      }
    }
  }
  final profile = [
    for (final depth in [1, 3, 6])
      {
        'depth_m': depth,
        'temperature_k': 297.15 - depth,
        'source_id': 'fixture',
        'method': 'measured',
        'valid_at': now.toIso8601String(),
      },
  ];
  final profileFacts = {...facts, 'water_temperature_profile': profile};
  final filtered = activityThermalLayers(profileFacts, now);
  final general = activityThermalLayers(
    {...profileFacts}..remove('working_depth_m'),
    now,
  );
  if (filtered.length == 1 && filtered.single.depthM == 3 && general.isEmpty) {
    route('working_depth_m', 'доступность слоя');
    route('water_temperature_profile', 'температура доступного слоя');
  }

  final baseline = [for (final model in models) model.assess(now, facts)];
  final internal = <String, int>{};
  for (var i = 0; i < models.length; i++) {
    final model = models[i];
    final fixed = _asObject(model.json['fixed_features']) ?? const {};
    final derived = {
      ...fixed,
      if (model is FishingExperienceModel)
        ...model.experienceFacts(facts, baseline[i]),
      if (model.json['use_biological_features'] == true)
        for (final entry in baseline[i].biology.entries)
          'bio_${entry.key}': entry.value.value,
    };
    for (final entry in derived.entries) {
      if (!facts.containsKey(entry.key) && entry.value != null) {
        internal.update(entry.key, (count) => count + 1, ifAbsent: () => 1);
      }
    }
  }
  int changed(JsonObject without) {
    var total = 0;
    for (var i = 0; i < models.length; i++) {
      final a = baseline[i].index;
      final b = models[i].assess(now, without).index;
      if (a != b && (a == null || b == null || (a - b).abs() > 1e-9)) total++;
    }
    return total;
  }

  stdout.writeln('''
# Покрытие входов мобильного индекса

Отчёт строится из OpenAPI, рабочего пакета модели и кода подготовки фактов.
Столбец «Маршрут» показывает настроенные способы применения. Последний
столбец показывает, у скольких из ${models.length} видов изменился итоговый индекс
при исключении одного поля из контрольного примера. Один пример проверяет
прохождение сигнала и не оценивает качество прогноза. Прочерк обозначает
отсутствие поля в прямых входах примера. «Внутри» означает, что пакет
или движок формирует поле для указанного количества видов после подготовки
общих фактов.

География участвует в допуске местных и бассейновых видов. Широта и долгота
входят в астрономические признаки, перечисленные ниже. Таксономия и признаки
видов приходят из пакета. Сравнение доступных слоёв проверяется отдельным
контрольным температурным профилем, поскольку API отдаёт только температуру
поверхности. «Да» в столбце API означает наличие поля в контракте. Для
`reported_weather_label` API предоставляет код погодного символа, у модели
отдельный словарь меток обучения.

| Поле | Есть в API | В переданных фактах | Маршрут | Изменился индекс |
| --- | --- | --- | --- | --- |''');
  final fields = {
    ...apiFields.keys,
    ...facts.keys,
    ...routes.keys,
    ...internal.keys,
  }.toList()..sort();
  for (final field in fields) {
    final source = apiFields[field];
    final api = source == null
        ? '—'
        : available(source)
        ? 'да'
        : 'нет';
    final passed = facts[field] != null;
    final effect = passed ? changed({...facts}..remove(field)).toString() : '—';
    final uses = routes[field]?.join(', ') ?? '—';
    final count = internal[field];
    final passedText = passed
        ? 'да'
        : (count == null ? 'нет' : 'внутри ($count)');
    stdout.writeln('| `$field` | $api | $passedText | $uses | $effect |');
  }
}
