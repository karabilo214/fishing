import 'dart:math' as math;

import 'package:fishtactix/features/bite_index/domain/discovery_package.dart';

/// Display scale of the bite activity index (docs/adr/0013):
/// I = 100 * r / (1 + r), r = mu / mu_typ, shown within [10, 85].
/// Typical conditions give 50. The index means fish activity relative to
/// typical conditions, not a catch probability.
abstract final class ActivityIndexScale {
  static const double minimum = 10;
  static const double maximum = 85;
  static const double typical = 50;

  static double fromRateRatio(double ratio) {
    if (!ratio.isFinite || ratio <= 0) {
      throw ArgumentError.value(ratio, 'ratio', 'Positive finite ratio');
    }
    return (100 * ratio / (1 + ratio)).clamp(minimum, maximum);
  }
}

enum BiteIndexStatus { computed, insufficientData, noModel }

class BiteIndexContribution {
  const new({
    required this.functionId,
    required this.status,
    required this.rateRatio,
    required this.missingFields,
    required this.outOfDomainFields,
  });

  final String functionId;
  final DiscoveryStatus status;
  final double? rateRatio;
  final List<String> missingFields;
  final List<String> outOfDomainFields;
}

class BiteIndexAssessment {
  const new({
    required this.status,
    required this.index,
    required this.indexLow,
    required this.indexHigh,
    required this.rateRatio,
    required this.completeness,
    required this.contributions,
  });

  final BiteIndexStatus status;
  final double? index;
  final double? indexLow;
  final double? indexHigh;
  final double? rateRatio;

  /// Share of the species' confirmed functions that applied; shown separately.
  final double? completeness;
  final List<BiteIndexContribution> contributions;
}

/// On-device bite activity index. Mirrors the Laravel `BiteIndexCalculator`
/// and the Python reference; shared fixtures keep all three identical.
BiteIndexAssessment assessBiteIndex(
  DiscoveryPackage package,
  String scientificName,
  Map<String, Object?> facts,
) {
  final functions =
      package.functions
          .where((f) => f.scientificName == scientificName)
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));
  if (functions.isEmpty) {
    return const BiteIndexAssessment(
      status: BiteIndexStatus.noModel,
      index: null,
      indexLow: null,
      indexHigh: null,
      rateRatio: null,
      completeness: null,
      contributions: [],
    );
  }
  var log = 0.0;
  var low = 0.0;
  var high = 0.0;
  var applicable = 0;
  final contributions = <BiteIndexContribution>[];
  for (final function in functions) {
    final check = function.check(facts);
    double? ratio;
    if (check.status == DiscoveryStatus.applicable) {
      final month = facts['month']! as int;
      final value = (facts[function.factor]! as num).toDouble();
      final delta =
          function.transformed(value) -
          function.transformed(function.typicalFor(month));
      final bounds = [
        function.coefficientLow * delta,
        function.coefficientHigh * delta,
      ]..sort();
      log += function.coefficient * delta;
      low += bounds[0];
      high += bounds[1];
      ratio = math.exp(function.coefficient * delta);
      applicable++;
    }
    contributions.add(
      BiteIndexContribution(
        functionId: function.id,
        status: check.status,
        rateRatio: ratio,
        missingFields: check.missing,
        outOfDomainFields: check.outside,
      ),
    );
  }
  final completeness = applicable / functions.length;
  if (applicable == 0) {
    return BiteIndexAssessment(
      status: BiteIndexStatus.insufficientData,
      index: null,
      indexLow: null,
      indexHigh: null,
      rateRatio: null,
      completeness: completeness,
      contributions: contributions,
    );
  }
  return BiteIndexAssessment(
    status: BiteIndexStatus.computed,
    index: ActivityIndexScale.fromRateRatio(math.exp(log)),
    indexLow: ActivityIndexScale.fromRateRatio(math.exp(low)),
    indexHigh: ActivityIndexScale.fromRateRatio(math.exp(high)),
    rateRatio: math.exp(log),
    completeness: completeness,
    contributions: contributions,
  );
}
