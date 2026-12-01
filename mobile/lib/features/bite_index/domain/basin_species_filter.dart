/// Basin species rank by activity; long lists retain displayed values above 50.
List<T> filterBasinSpecies<T>(List<T> species, double? Function(T) index) {
  final ranked = [
    for (final (position, fish) in species.indexed)
      (fish: fish, index: index(fish), position: position),
  ];
  if (species.length > 10) {
    ranked.removeWhere((entry) => (entry.index?.round() ?? 0) <= 50);
  }
  ranked.sort((a, b) {
    final rank = (b.index ?? -1).compareTo(a.index ?? -1);
    return rank != 0 ? rank : a.position.compareTo(b.position);
  });
  return [for (final entry in ranked) entry.fish];
}
