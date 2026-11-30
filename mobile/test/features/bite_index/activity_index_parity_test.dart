import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fishtactix/features/bite_index/domain/activity_index.dart';
import 'package:fishtactix/features/bite_index/domain/discovery_package.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shared fixtures from the backend keep device, server and research identical.
Object? fixture(String name) =>
    jsonDecode(File('../backend/tests/Fixtures/$name').readAsStringSync());

String packageJson(List<Object?> functions) => jsonEncode({
  'format': 'fishtactix.discovery-package/v1',
  'package_version': '9.9.9',
  'source_run': {'run_id': 'synthetic'},
  'index_mapping': null,
  'functions': functions,
  'experimental': <Object?>[],
});

String pin(String json) => sha256.convert(utf8.encode(json)).toString();

const Map<BiteIndexStatus, String> statusNames = {
  BiteIndexStatus.computed: 'computed',
  BiteIndexStatus.insufficientData: 'insufficient_data',
  BiteIndexStatus.noModel: 'no_model',
};

const Map<DiscoveryStatus, String> contributionNames = {
  DiscoveryStatus.applicable: 'applicable',
  DiscoveryStatus.missingFacts: 'missing_facts',
  DiscoveryStatus.outOfDomain: 'out_of_domain',
};

void main() {
  test('activity index scale matches the shared examples', () {
    for (final raw in fixture('activity-index-scale.json')! as List<Object?>) {
      final example = raw! as Map<String, Object?>;
      final ratio = (example['ratio']! as num).toDouble();
      final expected = example['index'] as num?;
      if (expected == null) {
        expect(
          () => ActivityIndexScale.fromRateRatio(ratio),
          throwsArgumentError,
        );
      } else {
        expect(
          ActivityIndexScale.fromRateRatio(ratio),
          closeTo(expected, 1e-10),
          reason: example['name']! as String,
        );
      }
    }
  });

  test('on-device assessment matches the server and research reference', () {
    final data =
        fixture('bite-index-assessments.json')! as Map<String, Object?>;
    final json = packageJson(data['functions']! as List<Object?>);
    final package = loadDiscoveryPackage(json, pin(json));
    for (final raw in data['cases']! as List<Object?>) {
      final scenario = raw! as Map<String, Object?>;
      final expected = scenario['expected']! as Map<String, Object?>;
      final actual = assessBiteIndex(
        package,
        scenario['scientific_name']! as String,
        scenario['facts']! as Map<String, Object?>,
      );
      final name = scenario['name']! as String;
      expect(statusNames[actual.status], expected['status'], reason: name);
      for (final (field, value) in [
        ('index', actual.index),
        ('rate_ratio', actual.rateRatio),
        ('completeness', actual.completeness),
      ]) {
        final want = expected[field] as num?;
        if (want == null) {
          expect(value, isNull, reason: '$name $field');
        } else {
          expect(value, closeTo(want, 1e-10), reason: '$name $field');
        }
      }
      final interval = expected['index_interval'] as List<Object?>?;
      if (interval != null) {
        expect(actual.indexLow, closeTo(interval[0]! as num, 1e-10));
        expect(actual.indexHigh, closeTo(interval[1]! as num, 1e-10));
      }
      expect(
        actual.contributions.map((c) => contributionNames[c.status]).toList(),
        (expected['contributions']! as List<Object?>)
            .map((c) => (c! as Map<String, Object?>)['status'])
            .toList(),
        reason: name,
      );
    }
  });

  test('a package is refused when its bytes do not match the pin', () {
    final json = packageJson(<Object?>[]);
    expect(
      () => loadDiscoveryPackage('$json ', pin(json)),
      throwsA(isA<DiscoveryPackageException>()),
    );
  });

  test('unconfirmed or inconsistent functions refuse the whole package', () {
    final data =
        fixture('bite-index-assessments.json')! as Map<String, Object?>;
    final base = (data['functions']! as List<Object?>).first!;
    for (final mutate in <void Function(Map<String, Object?>)>[
      (f) => f['status'] = 'supported_single_source',
      (f) => f['shape'] = 'quadratic',
      (f) => f['confidence_interval'] = [-0.01, 0.15],
      (f) => f['typical'] = {'value': 400.0, 'by_month': <String, Object?>{}},
      (f) => f['parameters'] = {'sigma': 1.0},
    ]) {
      final copy = jsonDecode(jsonEncode(base)) as Map<String, Object?>
        ..addAll({});
      mutate(copy);
      final json = packageJson([copy]);
      expect(
        () => loadDiscoveryPackage(json, pin(json)),
        throwsA(isA<DiscoveryPackageException>()),
      );
    }
  });
}
