import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

/// Shape of a confirmed discovery function (docs/adr/0012, docs/adr/0013).
enum DiscoveryShape {
  linear('exp(coefficient * (x - reference))'),
  log('exp(coefficient * (ln(x) - reference))'),
  gaussian('exp(coefficient * (x - reference)^2)');

  new(this.formula);

  final String formula;
}

/// Thrown when a package fails verification; the package is then not used.
class DiscoveryPackageException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => 'DiscoveryPackageException: $message';
}

enum DiscoveryStatus { applicable, missingFacts, outOfDomain }

/// One confirmed relationship, evaluated only inside its validated domain.
class DiscoveryFunction {
  const new({
    required this.id,
    required this.scientificName,
    required this.factor,
    required this.shape,
    required this.coefficient,
    required this.coefficientLow,
    required this.coefficientHigh,
    required this.reference,
    required this.rangeMin,
    required this.rangeMax,
    required this.countries,
    required this.methods,
    required this.months,
    required this.typical,
    required this.typicalByMonth,
  });

  final String id;
  final String scientificName;
  final String factor;
  final DiscoveryShape shape;
  final double coefficient;
  final double coefficientLow;
  final double coefficientHigh;
  final double reference;
  final double rangeMin;
  final double rangeMax;
  final List<String> countries;
  final List<String> methods;
  final List<int> months;
  final double typical;
  final Map<int, double> typicalByMonth;

  double typicalFor(int month) => typicalByMonth[month] ?? typical;

  double transformed(double x) => switch (shape) {
    DiscoveryShape.linear => x - reference,
    DiscoveryShape.log => math.log(x) - reference,
    DiscoveryShape.gaussian => (x - reference) * (x - reference),
  };

  /// Applicability for the facts: missing fields and out-of-domain fields.
  ({DiscoveryStatus status, List<String> missing, List<String> outside}) check(
    Map<String, Object?> facts,
  ) {
    final missing = [
      for (final field in ['country', 'method', 'month', factor])
        if (facts[field] == null) field,
    ];
    final outside = <String>[];
    final country = facts['country'];
    final method = facts['method'];
    final month = facts['month'];
    final value = facts[factor];
    if (value != null && (value is! num || !value.isFinite)) {
      throw ArgumentError.value(
        value,
        factor,
        'Finite numeric factor required',
      );
    }
    if (country != null && !countries.contains(country)) outside.add('country');
    if (method != null && !methods.contains(method)) outside.add('method');
    if (month != null && !months.contains(month)) outside.add('month');
    if (value is num && (value < rangeMin || value > rangeMax)) {
      outside.add(factor);
    }
    final status = missing.isNotEmpty
        ? DiscoveryStatus.missingFacts
        : outside.isNotEmpty
        ? DiscoveryStatus.outOfDomain
        : DiscoveryStatus.applicable;
    return (status: status, missing: missing, outside: outside);
  }
}

class DiscoveryPackage {
  const new({
    required this.version,
    required this.sha256,
    required this.functions,
  });

  final String version;
  final String sha256;
  final List<DiscoveryFunction> functions;
}

/// Verifies and parses a `fishtactix.discovery-package/v1` export. The
/// expected SHA-256 comes from trusted configuration, never from the package.
/// Mirrors the Laravel `DiscoveryPackageLoader`.
DiscoveryPackage loadDiscoveryPackage(String json, String expectedSha256) {
  final actual = sha256.convert(utf8.encode(json)).toString();
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(expectedSha256) ||
      actual != expectedSha256) {
    throw const DiscoveryPackageException('Checksum mismatch');
  }
  final root = _object(jsonDecode(json));
  if (root['format'] != 'fishtactix.discovery-package/v1' ||
      !root.containsKey('index_mapping') ||
      root['index_mapping'] != null) {
    throw const DiscoveryPackageException('Unsupported format');
  }
  final version = _string(root['package_version']);
  if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) {
    throw const DiscoveryPackageException('Semantic version required');
  }
  final functions = <String, DiscoveryFunction>{};
  for (final item in _list(root['functions'])) {
    final function = _function(_object(item));
    if (functions.containsKey(function.id)) {
      throw const DiscoveryPackageException('Duplicate function');
    }
    functions[function.id] = function;
  }
  for (final item in _list(root['experimental'])) {
    if (_object(item)['status'] == 'confirmed') {
      throw const DiscoveryPackageException('Confirmed entry hidden');
    }
  }
  return DiscoveryPackage(
    version: version,
    sha256: actual,
    functions: functions.values.toList(),
  );
}

DiscoveryFunction _function(Map<String, Object?> entry) {
  if (entry['status'] != 'confirmed' ||
      entry['link'] != 'log' ||
      entry['effect'] != 'rate_multiplier') {
    throw const DiscoveryPackageException('Only confirmed log-link functions');
  }
  final shape = DiscoveryShape.values.firstWhere(
    (s) => s.name == entry['shape'],
    orElse: () => throw const DiscoveryPackageException('Unsupported shape'),
  );
  if (entry['formula'] != shape.formula) {
    throw const DiscoveryPackageException('Formula mismatch');
  }
  final coefficient = _number(entry['coefficient']);
  final interval = _pair(entry['confidence_interval']);
  final reference = _number(entry['reference']);
  final applicability = _object(entry['applicability']);
  final range = _pair(applicability['factor_range']);
  if (interval.$1 > coefficient || interval.$2 < coefficient) {
    throw const DiscoveryPackageException('Coefficient outside interval');
  }
  if (interval.$1 <= 0 && interval.$2 >= 0) {
    throw const DiscoveryPackageException('Interval must exclude zero');
  }
  if (shape == DiscoveryShape.log && range.$1 <= 0) {
    throw const DiscoveryPackageException('Log needs positive domain');
  }
  if (shape == DiscoveryShape.gaussian) {
    final parameters = _object(entry['parameters']);
    final sigma = _number(parameters['sigma']);
    final optimum = _number(parameters['optimum']);
    if (interval.$2 >= 0 ||
        reference < range.$1 ||
        reference > range.$2 ||
        sigma <= 0 ||
        (optimum - reference).abs() > 1e-9 * math.max(1, optimum.abs()) ||
        (-1 / (2 * sigma * sigma) - coefficient).abs() >
            1e-6 * coefficient.abs()) {
      throw const DiscoveryPackageException('Gaussian inconsistent');
    }
  } else if (entry['parameters'] != null) {
    throw const DiscoveryPackageException('Unexpected parameters');
  }
  final evidence = _object(entry['evidence']);
  _string(evidence['licence']);
  final countries = _list(applicability['countries']).map(_string).toList();
  if (countries.isEmpty ||
      countries.any((c) => !RegExp(r'^[A-Z]{2}$').hasMatch(c))) {
    throw const DiscoveryPackageException('Country scope required');
  }
  final methods = _list(applicability['methods']).map(_string).toList();
  final months = _list(applicability['months']).map((m) {
    if (m is! int || m < 1 || m > 12) {
      throw const DiscoveryPackageException('Calendar months required');
    }
    return m;
  }).toList();
  if (methods.isEmpty || months.isEmpty) {
    throw const DiscoveryPackageException('Domain required');
  }
  final typical = _object(entry['typical']);
  final byMonth = <int, double>{};
  _object(typical['by_month']).forEach((key, value) {
    final month = int.tryParse(key);
    if (month == null || month < 1 || month > 12) {
      throw const DiscoveryPackageException('Typical month invalid');
    }
    byMonth[month] = _number(value);
  });
  final typicalValue = _number(typical['value']);
  for (final value in [typicalValue, ...byMonth.values]) {
    if (value < range.$1 || value > range.$2) {
      throw const DiscoveryPackageException('Typical outside domain');
    }
  }
  return DiscoveryFunction(
    id: _string(entry['id']),
    scientificName: _string(entry['scientific_name']),
    factor: _string(_object(entry['factor'])['name']),
    shape: shape,
    coefficient: coefficient,
    coefficientLow: interval.$1,
    coefficientHigh: interval.$2,
    reference: reference,
    rangeMin: range.$1,
    rangeMax: range.$2,
    countries: countries,
    methods: methods,
    months: months,
    typical: typicalValue,
    typicalByMonth: byMonth,
  );
}

Map<String, Object?> _object(Object? value) => value is Map<String, Object?>
    ? value
    : throw const DiscoveryPackageException('Object required');

List<Object?> _list(Object? value) => value is List<Object?>
    ? value
    : throw const DiscoveryPackageException('List required');

String _string(Object? value) => value is String && value.isNotEmpty
    ? value
    : throw const DiscoveryPackageException('Text required');

double _number(Object? value) => value is num && value.isFinite
    ? value.toDouble()
    : throw const DiscoveryPackageException('Finite number required');

(double, double) _pair(Object? value) {
  final list = _list(value);
  if (list.length != 2) {
    throw const DiscoveryPackageException('Pair required');
  }
  final pair = (_number(list[0]), _number(list[1]));
  if (pair.$1 > pair.$2) {
    throw const DiscoveryPackageException('Reversed interval');
  }
  return pair;
}
