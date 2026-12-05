import 'dart:convert';

import 'package:meta/meta.dart';

typedef ActivitySpecies = ({String name, String? family});

@immutable
class ActivityRequest {
  new(
    this.waterbody,
    this.at,
    Map<String, Object?> facts,
    Iterable<ActivitySpecies> species,
  ) : facts = Map.unmodifiable(facts),
      species = List.unmodifiable(species),
      factsKey = jsonEncode(facts);

  final String waterbody;
  final DateTime at;
  final Map<String, Object?> facts;
  final List<ActivitySpecies> species;
  final String factsKey;
  late final String _speciesKey = jsonEncode([
    for (final fish in species) [fish.name, fish.family],
  ]);

  @override
  bool operator ==(Object other) =>
      other is ActivityRequest &&
      waterbody == other.waterbody &&
      at == other.at &&
      factsKey == other.factsKey &&
      _speciesKey == other._speciesKey;

  @override
  int get hashCode => Object.hash(waterbody, at, factsKey, _speciesKey);
}
