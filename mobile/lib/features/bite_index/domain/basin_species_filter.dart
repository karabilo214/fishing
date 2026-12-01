/// Geographically admitted species rank by activity without hiding low values.
List<T> filterBasinSpecies<T>(List<T> species, double? Function(T) index) {
  final ranked =
      [
        for (final (position, fish) in species.indexed)
          (fish: fish, index: index(fish), position: position),
      ]..sort((a, b) {
        final rank = (b.index ?? -1).compareTo(a.index ?? -1);
        return rank != 0 ? rank : a.position.compareTo(b.position);
      });
  return [for (final entry in ranked) entry.fish];
}
