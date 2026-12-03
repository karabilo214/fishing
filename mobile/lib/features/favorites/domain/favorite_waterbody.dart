import 'package:fishtactix/features/map/domain/waterbody_names.dart';

/// A waterbody the user marked as favourite (roadmap 2.3.6).
class FavoriteWaterbody {
  const new({
    required this.waterbodyId,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.addedAt,
    this.names = const WaterbodyNames(),
  });

  final String waterbodyId;

  /// Many waterbodies have no name in the sources.
  final String? name;
  final WaterbodyNames names;

  String? localizedName(String locale) => names.resolve(name, locale);

  /// A point inside the waterbody, to show it on the map.
  final double? latitude;
  final double? longitude;
  final DateTime addedAt;
}
