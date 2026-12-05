import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/species/domain/angling_species.dart';

void main() {
  final directory = Platform.script.resolve('../assets/models/');
  String read(String name) =>
      File.fromUri(directory.resolve(name)).readAsStringSync();
  Map<String, Object?> object(Object? value) => value! as Map<String, Object?>;
  final source = read('hybrid_activity.json');
  final model = object(jsonDecode(source));
  final labels = object(object(jsonDecode(read('fish_names.json')))['names']);
  final experience = object(jsonDecode(read('fishing_experience.json')));
  final fish = anglingSpecies(AnglingWater.freshwater).toSet();
  final shared = object(model['shared_model']);

  Map<String, Object?> select(
    Map<String, Object?> input, {
    bool deferDecoding = false,
  }) => {
    for (final name in fish)
      if (input.containsKey(name))
        name: deferDecoding ? jsonEncode(input[name]) : input[name],
  };

  final version = experience['version']! as String;
  final result = {
    'format': 'activity-runtime/v1',
    'base_version': sha256.convert(utf8.encode(source)).toString(),
    'version': sha256.convert(utf8.encode('$source\n$version')).toString(),
    'experience_version': version,
    'names': select(labels),
    'model': {
      ...model,
      'taxa': select(object(model['taxa'])),
      'shared_model': {
        ...shared,
        'biology_profiles': select(
          object(shared['biology_profiles']),
          deferDecoding: true,
        ),
        'species_support': select(object(shared['species_support'])),
      },
    },
  };
  File.fromUri(directory.resolve('activity_runtime.json'))
      .writeAsStringSync('${jsonEncode(result)}\n');
}
