import 'package:fishtactix/features/map/domain/map_models.dart';
import 'package:fishtactix/features/map/domain/outline.dart';
import 'package:fishtactix/features/weather/domain/weather_facts.dart';

/// Straight distance to the selected section or known outline,
/// not a road route.
double? waterbodySelectionDistance(WaterbodyFacts facts, GridPoint? user) {
  if (user == null) return null;
  final section = facts.section;
  if (section != null) {
    return Outline.pointDistanceMeters(
      user.latitude,
      user.longitude,
      section.latitude,
      section.longitude,
    );
  }
  final distance = facts.outline?.distanceMeters(user.latitude, user.longitude);
  return distance != null && distance.isFinite ? distance : null;
}
