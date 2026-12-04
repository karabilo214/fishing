/// Map data from the API: base map styles and a waterbody's depths.
library;

import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:fishtactix/features/map/domain/waterbody_names.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// A MapLibre style with its required attribution and offline limits.
class Basemap {
  const new({
    required this.id,
    required this.styleUrl,
    required this.attribution,
    this.offlineMaxTiles,
    this.offlineMaxBytes,
    this.offlineMaxParallel,
  });

  factory fromJson(Map<String, Object?> json) {
    final offline = json['offline'] as Map<String, Object?>? ?? const {};
    return Basemap(
      id: json['id']! as String,
      styleUrl: json['style_url']! as String,
      attribution: json['attribution']! as String,
      offlineMaxTiles: offline['max_tiles'] as int?,
      offlineMaxBytes: offline['max_bytes'] as int?,
      offlineMaxParallel: offline['max_parallel'] as int?,
    );
  }

  /// Built into the app so the map opens on the very first start without a
  /// network (ADR-0016).
  static const fallback = Basemap(
    id: 'openfreemap-liberty',
    styleUrl: 'https://tiles.openfreemap.org/styles/liberty',
    attribution: '© OpenFreeMap © OpenMapTiles © OpenStreetMap contributors',
    offlineMaxTiles: 3000,
    offlineMaxBytes: 52428800,
    offlineMaxParallel: 4,
  );

  final String id;
  final String styleUrl;
  final String attribution;

  /// Provider limits for one offline download; null means none is set.
  final int? offlineMaxTiles;
  final int? offlineMaxBytes;
  final int? offlineMaxParallel;

  Map<String, Object?> toJson() => {
    'id': id,
    'style_url': styleUrl,
    'attribution': attribution,
    'offline': {
      'max_tiles': offlineMaxTiles,
      'max_bytes': offlineMaxBytes,
      'max_parallel': offlineMaxParallel,
    },
  };
}

/// The nearest waterbody to a tapped point.
class WaterbodySummary {
  const new({
    required this.id,
    required this.name,
    required this.distanceM,
    this.names = const WaterbodyNames(),
  });

  factory fromJson(Map<String, Object?> json) => WaterbodySummary(
    id: json['id']! as String,
    name: json['name'] as String?,
    names: WaterbodyNames.fromJson(json),
    distanceM: (json['distance_m'] as num?)?.toDouble(),
  );

  final String id;

  /// Many waterbodies have no name in the source.
  final String? name;
  final WaterbodyNames names;

  String? localizedName(String locale) => names.resolve(name, locale);
  final double? distanceM;
}

/// Depth display modes (spec §3, docs/BATHYMETRY.md).
enum DepthMode {
  /// Measured depth zones.
  measured('A'),

  /// Only a reported overall depth.
  general('B'),

  /// Nothing measured.
  none('C');

  new(this.code);

  final String code;

  static DepthMode fromCode(String code) => switch (code) {
    'A' => measured,
    'B' => general,
    _ => none,
  };
}

/// `GET /waterbodies/{id}/depths`.
class WaterbodyDepths {
  const new({
    required this.mode,
    required this.meanDepthM,
    required this.meanDepthModelled,
    required this.deepestMinM,
    required this.deepestMaxM,
    required this.attributions,
    required this.zones,
    this.measuredSources = const {},
  });

  factory fromJson(Map<String, Object?> json) {
    final mean = json['mean_depth'] as Map<String, Object?>?;
    final deepest = json['deepest_zone'] as Map<String, Object?>?;
    final datasets = (json['datasets'] as List<Object?>? ?? const [])
        .cast<Map<String, Object?>>();
    return WaterbodyDepths(
      mode: DepthMode.fromCode(json['mode']! as String),
      meanDepthM: (mean?['value_m'] as num?)?.toDouble(),
      meanDepthModelled: mean?['status'] == 'modelled',
      deepestMinM: (deepest?['min_m'] as num?)?.toDouble(),
      deepestMaxM: (deepest?['max_m'] as num?)?.toDouble(),
      measuredSources: {
        for (final d in datasets)
          if (d['id'] case final String id)
            id: d['title'] is String ? d['title']! as String : id,
      },
      attributions: [
        for (final d in datasets)
          if (d['attribution'] case final String a) a,
      ],
      zones: json['zones']! as Map<String, Object?>,
    );
  }

  final DepthMode mode;
  final double? meanDepthM;

  /// A geostatistical estimate, not a survey: always labelled as such.
  final bool meanDepthModelled;

  /// The deepest measured class; the exact maximum is not known.
  final double? deepestMinM;
  final double? deepestMaxM;
  final List<String> attributions;
  final Map<String, String> measuredSources;

  /// Declared datasets represented by measured zones.
  Map<String, String> get reliefSources {
    if (mode != DepthMode.measured) return const {};
    final ids = <String>{};
    for (final raw in zones['features'] as List<Object?>? ?? const []) {
      if (raw is Map<String, Object?> &&
          raw['properties'] is Map<String, Object?>) {
        final properties = raw['properties']! as Map<String, Object?>;
        if (properties['dataset'] case final String id) ids.add(id);
      }
    }
    return {
      for (final entry in measuredSources.entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// GeoJSON FeatureCollection of measured zones; empty unless
  /// [DepthMode.measured].
  final Map<String, Object?> zones;

  bool get hasZones =>
      (zones['features'] as List<Object?>? ?? const []).isNotEmpty;
}

/// Source waterbody categories (`kind`).
enum WaterbodyKind { lake, reservoir, regulatedLake, river, unknown }

/// `GET /waterbodies/{id}` without its outline.
class WaterbodyDetails {
  const new({
    required this.kind,
    required this.areaM2,
    required this.centroidLatitude,
    required this.centroidLongitude,
    this.source,
    this.sourceRecord,
    this.nameSource,
    this.countryCode,
    this.autoCompletionBoundaryProjected = false,
  });

  factory fromJson(Map<String, Object?> json) {
    final centroid = json['centroid']! as Map<String, Object?>;
    return WaterbodyDetails(
      source: (json['source'] as Map<String, Object?>?)?['id'] as String?,
      sourceRecord:
          (json['source'] as Map<String, Object?>?)?['record'] as String?,
      nameSource: json['name_source'] as String?,
      autoCompletionBoundaryProjected: json.containsKey(
        'auto_completion_boundary',
      ),
      countryCode: json['country_code'] as String?,
      kind: switch (json['kind']) {
        'reservoir' => WaterbodyKind.reservoir,
        'regulated_lake' => WaterbodyKind.regulatedLake,
        'river' => WaterbodyKind.river,
        'lake' => WaterbodyKind.lake,
        _ => WaterbodyKind.unknown,
      },
      areaM2: (json['area_m2'] as num?)?.toDouble(),
      centroidLatitude: (centroid['latitude']! as num).toDouble(),
      centroidLongitude: (centroid['longitude']! as num).toDouble(),
    );
  }

  final String? source;
  final String? sourceRecord;
  final String? nameSource;
  final String? countryCode;
  final bool autoCompletionBoundaryProjected;
  final WaterbodyKind kind;
  final double? areaM2;

  /// A point inside the waterbody; the weather is asked for here.
  final double centroidLatitude;
  final double centroidLongitude;
}

typedef RiverSection = ({double latitude, double longitude});

/// What the map shows for one waterbody, from the network or saved earlier.
class WaterbodyFacts {
  const new({
    required this.summary,
    required this.depths,
    required this.fetchedAt,
    this.details,
    this.outline,
    this.weather,
    this.weatherFetchedAt,
    this.section,
  });

  /// Saved facts older than this are shown at once and refreshed when the
  /// network allows; newer ones are not requested again.
  static const refreshAfter = Duration(days: 7);

  /// Weather is reused for this long, like on the home screen (MET terms).
  static const weatherRefreshAfter = Duration(minutes: 30);

  final WaterbodySummary summary;
  final WaterbodyDepths depths;
  final DateTime fetchedAt;

  /// Missing in copies saved before the card had them.
  final WaterbodyDetails? details;
  final Outline? outline;

  /// Current weather over the waterbody and when it was fetched.
  final ForecastFacts? weather;
  final DateTime? weatherFetchedAt;

  /// Private tapped location; independent of the river's overall extent.
  final RiverSection? section;

  GridPoint? get weatherLocation {
    final selected = section;
    final source = details;
    if (selected != null) {
      return GridPoint.rounded(selected.latitude, selected.longitude);
    }
    return source == null
        ? null
        : GridPoint.rounded(source.centroidLatitude, source.centroidLongitude);
  }

  String get travelKey => section == null
      ? summary.id
      : '${summary.id}/${section!.latitude}/${section!.longitude}';

  /// Copies saved before the card had details are refreshed at once.
  bool isStale(DateTime now) =>
      details == null ||
      !summary.names.projected ||
      !details!.autoCompletionBoundaryProjected ||
      now.difference(fetchedAt) >= refreshAfter;

  bool weatherIsStale(DateTime now) {
    final at = weatherFetchedAt;
    return at == null || now.difference(at) >= weatherRefreshAfter;
  }

  WaterbodyFacts withWeather(ForecastFacts weather, DateTime fetchedAt) =>
      WaterbodyFacts(
        summary: summary,
        depths: depths,
        fetchedAt: this.fetchedAt,
        details: details,
        outline: outline,
        weather: weather,
        weatherFetchedAt: fetchedAt,
        section: section,
      );

  WaterbodyFacts atSection(
    RiverSection point, {
    ForecastFacts? weather,
    DateTime? weatherFetchedAt,
  }) => WaterbodyFacts(
    summary: summary,
    depths: depths,
    fetchedAt: fetchedAt,
    details: details,
    outline: outline,
    section: point,
    weather: weather,
    weatherFetchedAt: weatherFetchedAt,
  );
}

/// Travel by car to the nearest shore point (`GET /waterbodies/{id}/route`).
class TravelEstimate {
  const new({
    required this.distanceM,
    required this.durationS,
    this.provider,
    this.attribution,
  });

  /// Null values: the provider knows no road route.
  factory fromJson(Map<String, Object?> json) {
    final route = json['route'] as Map<String, Object?>?;
    if (route != null) {
      final distance = route['distance_m'];
      final duration = route['duration_s'];
      if (distance is! num ||
          duration is! num ||
          !distance.isFinite ||
          !duration.isFinite ||
          distance < 0 ||
          duration < 0) {
        throw const FormatException('Invalid route values.');
      }
    }
    return TravelEstimate(
      distanceM: (route?['distance_m'] as num?)?.toDouble(),
      durationS: (route?['duration_s'] as num?)?.toDouble(),
      provider: json['provider'] as String?,
      attribution: json['attribution'] as String?,
    );
  }

  final double? distanceM;
  final double? durationS;
  final String? provider;
  final String? attribution;

  bool get found => distanceM != null && durationS != null;
}

/// A historical route observation, not a guaranteed current travel time.
class SavedTravelEstimate {
  const new({required this.estimate, required this.fetchedAt});
  final TravelEstimate estimate;
  final DateTime fetchedAt;
}
