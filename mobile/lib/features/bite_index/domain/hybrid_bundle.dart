import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/bite_index/domain/activity_request.dart';
import 'package:fishtactix/features/bite_index/domain/hybrid_activity.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_engine.dart';
import 'package:fishtactix/features/fishing_experience/domain/fishing_experience_model.dart';

class HybridBundle {
  new(String content, {this.localizedNames = const {}, this.experience})
    : version = sha256
          .convert(
            utf8.encode(
              experience == null ? content : '$content\n${experience.version}',
            ),
          )
          .toString(),
      baseVersion = sha256.convert(utf8.encode(content)).toString(),
      json = jsonDecode(content) as Map<String, Object?> {
    if (json['format'] != 'experimental-hybrid-mobile/v1' ||
        json['experimental'] != true) {
      throw const FormatException('Unsupported hybrid activity package');
    }
  }

  new _runtime(
    this.json,
    this.baseVersion,
    this.version,
    this.localizedNames,
    this.experience,
  );

  factory runtime(String content, {FishingExperienceEngine? experience}) {
    final data = jsonDecode(content) as Map<String, Object?>;
    final model = data['model'];
    if (data['format'] != 'activity-runtime/v1' ||
        model is! Map<String, Object?> ||
        model['format'] != 'experimental-hybrid-mobile/v1' ||
        model['experimental'] != true ||
        (experience != null &&
            data['experience_version'] != experience.version)) {
      throw const FormatException('Unsupported activity runtime package');
    }
    final baseVersion = data['base_version']! as String;
    return HybridBundle._runtime(
      model,
      baseVersion,
      experience == null ? baseVersion : data['version']! as String,
      data['names']! as Map<String, Object?>,
      experience,
    );
  }

  Future<Map<String, HybridAssessment>> Function(ActivityRequest)?
  evaluateInBackground;

  Future<Map<String, HybridAssessment>> assess(ActivityRequest request) async {
    final evaluate = evaluateInBackground;
    return evaluate == null ? assessLocally(request) : await evaluate(request);
  }

  Map<String, HybridAssessment> assessLocally(ActivityRequest request) => {
    for (final fish in request.species)
      if (modelFor(
            fish.name,
            family: fish.family,
          )?.assess(request.at, request.facts)
          case final HybridAssessment assessment)
        fish.name: assessment,
  };

  final String version;
  final String baseVersion;
  final Map<String, Object?> json;
  final FishingExperienceEngine? experience;
  final Map<String, Object?> localizedNames;
  List<HybridActivityModel> get models => (json['models']! as List<Object?>)
      .map((m) => _model(m! as Map<String, Object?>))
      .toList();
  HybridActivityModel _model(Map<String, Object?> data, {String? family}) {
    final engine = experience;
    return engine == null
        ? HybridActivityModel(data)
        : FishingExperienceModel(
            {...data, '_base_model_version': baseVersion},
            engine,
            family,
          );
  }

  HybridActivityModel? modelFor(String name, {String? family}) {
    final raw = json['shared_model'];
    if (raw is! Map<String, Object?>) {
      return models.where((m) => m.species == name).firstOrNull;
    }
    final taxa = json['taxa']! as Map<String, Object?>;
    final taxon = taxa[name] as Map<String, Object?>?;
    final context =
        taxon?['context'] as Map<String, Object?>? ??
        {'taxon_name': name, 'taxon_family': ?family};
    final groups = raw['reference_groups']! as Map<String, Object?>;
    final key = [
      'species/$name',
      'family/${context['taxon_family']}',
      'order/${context['taxon_order']}',
      'all',
    ].firstWhere(groups.containsKey);
    final profiles = raw['biology_profiles']! as Map<String, Object?>;
    final support = raw['species_support']! as Map<String, Object?>;
    final profile = profiles[name];
    return _model({
      ...raw,
      'scientific_name': name,
      'fixed_features': context,
      'references': groups[key],
      'biology_definitions':
          (profile is String ? jsonDecode(profile) : profile) ??
          <String, Object?>{},
      'cohort': 'shared/$name',
      'direct_species_support': support[name] ?? 0,
    }, family: context['taxon_family'] as String?);
  }

  String displayName(String name, String language) {
    final locale = language.toLowerCase().split(RegExp('[-_]')).first;
    final taxa = json['taxa'] as Map<String, Object?>?;
    final taxon = taxa?[name] as Map<String, Object?>?;
    final names = taxon?['names'] as Map<String, Object?>?;
    final reviewed = localizedNames[name] as Map<String, Object?>?;
    for (final value in [reviewed?[locale], names?[locale]]) {
      if (value is! String || value.trim().isEmpty) continue;
      final label = value.trim();
      if ((locale == 'ru' || locale == 'uk') &&
          (!RegExp('[А-Яа-яЁёІіЇїЄєҐґ]').hasMatch(label) ||
              RegExp('[A-Za-z]').hasMatch(label))) {
        continue;
      }
      return label[0].toUpperCase() + label.substring(1);
    }
    return name;
  }

  List<Map<String, Object?>> validation(String cohort) {
    if (cohort.startsWith('shared/')) {
      final all = json['shared_validation']! as Map<String, Object?>;
      final bySpecies = all['by_species']! as Map<String, Object?>;
      final specific = bySpecies[cohort.substring(7)] as Map<String, Object?>?;
      return [
        {
          ...specific ?? all,
          'scheme': 'future_time',
          'transferred': specific == null,
        },
      ];
    }
    return (json['validation']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .where((v) => v['cohort'] == cohort)
        .toList();
  }
}
