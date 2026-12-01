import 'dart:math' as math;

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
  });

  /// `GET /waterbodies/nearby` item as stored locally.
  factory fromJson(Map<String, Object?> json) {
    final centroid = json['centroid'] as Map<String, Object?>?;
    return SuggestedWaterbody(
      id: json['id']! as String,
      name: json['name'] as String?,
      kind: json['kind'] as String?,
      areaM2: (json['area_m2'] as num?)?.toDouble(),
      latitude: (centroid?['latitude'] as num?)?.toDouble(),
      longitude: (centroid?['longitude'] as num?)?.toDouble(),
      distanceM: (json['distance_m'] as num?)?.toDouble(),
      favorite: false,
    );
  }

  final String id;
  final String? name;

  /// lake, reservoir or regulated_lake; null for a favourite not loaded yet.
  final String? kind;
  final double? areaM2;

  /// A point inside the waterbody (opens it on the map).
  final double? latitude;
  final double? longitude;

  /// From the approximate position the list was made for.
  final double? distanceM;
  final bool favorite;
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
        kind: byId[f.id]?.kind,
        areaM2: byId[f.id]?.areaM2,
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
