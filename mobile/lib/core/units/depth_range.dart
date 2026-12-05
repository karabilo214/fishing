typedef DepthRange = ({double minM, double maxM});

DepthRange? readDepthRange(Object? value) {
  if (value is! Map<String, Object?> || value.length != 2) return null;
  final min = value['min'];
  final max = value['max'];
  if (min is! num ||
      max is! num ||
      !min.isFinite ||
      !max.isFinite ||
      min < 0 ||
      min > max) {
    return null;
  }
  return (minM: min.toDouble(), maxM: max.toDouble());
}

Map<String, double> depthRangeJson(DepthRange range) => {
  'min': range.minM,
  'max': range.maxM,
};
