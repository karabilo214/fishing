/// Map data from the API: base map styles and a waterbody's depths.
library;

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
  const new({required this.id, required this.name, required this.distanceM});

  factory fromJson(Map<String, Object?> json) => WaterbodySummary(
    id: json['id']! as String,
    name: json['name'] as String?,
    distanceM: (json['distance_m'] as num?)?.toDouble(),
  );

  final String id;

  /// Many waterbodies have no name in the source.
  final String? name;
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

  /// GeoJSON FeatureCollection of measured zones; empty unless
  /// [DepthMode.measured].
  final Map<String, Object?> zones;

  bool get hasZones =>
      (zones['features'] as List<Object?>? ?? const []).isNotEmpty;
}

/// What the map shows for one waterbody, from the network or saved earlier.
class WaterbodyFacts {
  const new({
    required this.summary,
    required this.depths,
    required this.fetchedAt,
  });

  /// Saved facts older than this are shown at once and refreshed when the
  /// network allows; newer ones are not requested again.
  static const refreshAfter = Duration(days: 7);

  final WaterbodySummary summary;
  final WaterbodyDepths depths;
  final DateTime fetchedAt;

  bool isStale(DateTime now) => now.difference(fetchedAt) >= refreshAfter;
}
