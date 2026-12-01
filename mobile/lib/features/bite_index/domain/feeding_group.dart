/// Feeding groups the bite model is built for (ADR-0015). Which species of a
/// waterbody belong to a group needs sources, so the app lists the groups,
/// not guessed species.
enum FeedingGroup {
  piscivores,
  benthivores,
  planktivores,
  herbivores,
  omnivores,
}
