/// Long basin lists show only species whose displayed activity exceeds fifty.
List<T> filterBasinSpecies<T>(List<T> species, double? Function(T) index) {
  if (species.length <= 10) return species;
  return [
    for (final fish in species)
      if ((index(fish)?.round() ?? 0) > 50) fish,
  ];
}
