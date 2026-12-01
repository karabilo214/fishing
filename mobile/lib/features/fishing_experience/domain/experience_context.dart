/// Only extratropical calendar seasons are resolved; tropical wet/dry seasons
/// need regional source data and are never guessed from a month.
Map<String, Object?> experienceContext(DateTime date, double? latitude) {
  if (latitude == null ||
      !latitude.isFinite ||
      latitude.abs() <= 23.44 ||
      latitude.abs() > 90) {
    return const {};
  }
  final month = latitude >= 0 ? date.month : (date.month + 5) % 12 + 1;
  final season = switch (month) {
    12 || 1 || 2 => 'winter',
    3 || 4 || 5 => 'spring',
    6 || 7 || 8 => 'summer',
    _ => 'autumn',
  };
  return {'local_season': season};
}
