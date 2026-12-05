import 'dart:math' as math;

import 'package:fishtactix/features/bite_index/domain/waterbody_activity.dart';
import 'package:fishtactix/features/map/domain/waterbody_names.dart';

/// A picture of a waterbody from an open source, with the credit its
/// licence requires (shown on the picture).
class WaterbodyImage {
  const new({required this.url, required this.kind, required this.attribution});

  static WaterbodyImage? fromJson(Object? json) {
    if (json is! Map<String, Object?>) {
      return null;
    }
    final url = json['url'];
    final attribution = json['attribution'];
    if (url is! String || attribution is! String) {
      return null;
    }
    return WaterbodyImage(
      url: url,
      kind: json['kind'] as String? ?? 'photo',
      attribution: attribution,
    );
  }

  /// Relative to the API root; carries a version, so it is a cache key.
  final String url;

  /// photo or satellite.
  final String kind;
  final String attribution;
}

/// Outer rings of a GeoJSON MultiPolygon as (longitude, latitude) pairs.
List<List<(double, double)>> outlineRings(Object? geojson) {
  if (geojson is! Map<String, Object?>) return const [];
  final coordinates = geojson['coordinates'] as List<Object?>?;
  if (coordinates == null) return const [];
  final lines = switch (geojson['type']) {
    'LineString' => <Object?>[coordinates],
    'MultiLineString' => coordinates,
    'MultiPolygon' => [
      for (final polygon in coordinates) (polygon! as List<Object?>).first,
    ],
    _ => <Object?>[],
  };
  return [
    for (final line in lines)
      [
        for (final point in line! as List<Object?>)
          (
            ((point! as List<Object?>)[0]! as num).toDouble(),
            ((point as List<Object?>)[1]! as num).toDouble(),
          ),
      ],
  ];
}

/// A waterbody offered on the home screen: the user's favourites first, then
/// the nearest ones. Ranked by bite forecast once the model is on the device.
class SuggestedWaterbody {
  const new({
    required this.id,
    required this.name,
    required this.kind,
    required this.areaM2,
    required this.latitude,
    required this.longitude,
    required this.distanceM,
    required this.favorite,
    this.outline = const [],
    this.image,
    this.meanDepthM,
    this.source,
    this.axisOnly = false,
    this.names = const WaterbodyNames(),
  });

  /// `GET /waterbodies/nearby` item as stored locally.
  factory fromJson(Map<String, Object?> json) {
    final centroid = json['centroid'] as Map<String, Object?>?;
    return SuggestedWaterbody(
      id: json['id']! as String,
      name: json['name'] as String?,
      names: WaterbodyNames.fromJson(json),
      kind: json['kind'] as String?,
      source: (json['source'] as Map<String, Object?>?)?['id'] as String?,
      axisOnly: [
        'LineString',
        'MultiLineString',
      ].contains((json['outline_preview'] as Map<String, Object?>?)?['type']),
      areaM2: (json['area_m2'] as num?)?.toDouble(),
      meanDepthM:
          ((json['depth_avg'] as Map<String, Object?>?)?['value_m'] as num?)
              ?.toDouble(),
      latitude: (centroid?['latitude'] as num?)?.toDouble(),
      longitude: (centroid?['longitude'] as num?)?.toDouble(),
      distanceM: (json['distance_m'] as num?)?.toDouble(),
      favorite: false,
      outline: outlineRings(json['outline_preview']),
      image: WaterbodyImage.fromJson(json['image']),
    );
  }

  final String id;
  final String? name;
  final WaterbodyNames names;

  String? localizedName(String locale) => names.resolve(name, locale);

  /// Source kind, including river; null for a favourite not loaded yet.
  final String? kind;
  final String? source;
  final bool axisOnly;
  final double? areaM2;
  final double? meanDepthM;

  /// A point inside the waterbody (opens it on the map).
  final double? latitude;
  final double? longitude;

  /// From the approximate position the list was made for.
  final double? distanceM;
  final bool favorite;

  /// Light outline for a silhouette when there is no picture.
  final List<List<(double, double)>> outline;
  final WaterbodyImage? image;
}

/// Favourites within [favoriteRadiusM] first, then the nearest others, then
/// distant favourites; nearest first in each part, without repeats. A far
/// favourite is not offered over a lake next to the user. [from] is the
/// approximate position for favourites' distance.
List<SuggestedWaterbody> suggest({
  required List<SuggestedWaterbody> nearby,
  required List<SuggestedWaterbody> favorites,
  required (double, double)? from,
  int limit = 10,
  double favoriteRadiusM = 50000,
}) {
  final byId = {for (final n in nearby) n.id: n};
  final favs = [
    for (final f in favorites)
      SuggestedWaterbody(
        id: f.id,
        name: f.name ?? byId[f.id]?.name,
        names: byId[f.id]?.names.projected == true
            ? byId[f.id]!.names
            : f.names,
        kind: byId[f.id]?.kind,
        source: byId[f.id]?.source ?? f.source,
        axisOnly: byId[f.id]?.axisOnly ?? f.axisOnly,
        areaM2: byId[f.id]?.areaM2,
        meanDepthM: byId[f.id]?.meanDepthM ?? f.meanDepthM,
        latitude: f.latitude,
        longitude: f.longitude,
        distanceM:
            byId[f.id]?.distanceM ??
            switch ((from, f.latitude, f.longitude)) {
              ((final lat, final lon), final flat?, final flon?) =>
                haversineMeters(lat, lon, flat, flon),
              _ => null,
            },
        favorite: true,
        outline: byId[f.id]?.outline ?? const [],
        image: byId[f.id]?.image,
      ),
  ]..sort(_byDistance);
  final ids = {for (final f in favs) f.id};
  final rest = [
    for (final n in nearby)
      if (!ids.contains(n.id)) n,
  ]..sort(_byDistance);
  bool near(SuggestedWaterbody f) =>
      f.distanceM != null && f.distanceM! <= favoriteRadiusM;
  return [
    ...favs.where(near),
    ...rest,
    ...favs.where((f) => !near(f)),
  ].take(limit).toList();
}

int _byDistance(SuggestedWaterbody a, SuggestedWaterbody b) =>
    (a.distanceM ?? double.infinity).compareTo(b.distanceM ?? double.infinity);

/// Great-circle distance in metres.
double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371008.8;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Rank by the number shown on the card, then by the evidence behind it.
({List<SuggestedWaterbody> items, bool recommendFirst}) rankByActivity(
  List<SuggestedWaterbody> items,
  Map<String, WaterbodyActivity?> activities,
) {
  final order = {for (var i = 0; i < items.length; i++) items[i].id: i};
  int compareEvidence(SuggestedWaterbody a, SuggestedWaterbody b) =>
      _compareEvidence(activities[a.id], activities[b.id]);

  final ranked = [...items]
    ..sort((a, b) {
      final evidence = compareEvidence(a, b);
      if (evidence != 0) return evidence;
      final distance = _byDistance(a, b);
      return distance != 0 ? distance : order[a.id]!.compareTo(order[b.id]!);
    });
  return (
    items: ranked,
    recommendFirst:
        ranked.isNotEmpty &&
        activities[ranked.first.id]?.index != null &&
        (ranked.length == 1 || compareEvidence(ranked[0], ranked[1]) < 0),
  );
}

int _compareEvidence(WaterbodyActivity? a, WaterbodyActivity? b) {
  final index = (b?.index?.round() ?? -1).compareTo(a?.index?.round() ?? -1);
  if (index != 0 || a?.index == null || b?.index == null) return index;

  final presence = (a!.regional ? 1 : 0).compareTo(b!.regional ? 1 : 0);
  if (presence != 0) return presence;
  final completeness = (b.completeness ?? -1).compareTo(a.completeness ?? -1);
  if (completeness != 0) return completeness;
  return (b.forecastUpdatedAt?.millisecondsSinceEpoch ?? 0).compareTo(
    a.forecastUpdatedAt?.millisecondsSinceEpoch ?? 0,
  );
}
