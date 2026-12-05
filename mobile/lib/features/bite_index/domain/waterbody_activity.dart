class WaterbodyActivity {
  const new({
    required this.species,
    required this.index,
    required this.regional,
    this.geographyScope,
    this.completeness,
    this.forecastUpdatedAt,
  });

  final String species;
  final double? index;
  final bool regional;
  final String? geographyScope;
  final double? completeness;
  final DateTime? forecastUpdatedAt;
}
