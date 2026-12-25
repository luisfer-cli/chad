/// Returns duplicate occurrences after the first, comparing the full PGN verbatim.
List<int> findExactDuplicateIndexes(List<String> games) {
  final seen = <String>{};
  final duplicates = <int>[];
  for (var i = 0; i < games.length; i++) {
    if (!seen.add(games[i])) duplicates.add(i);
  }
  return duplicates;
}
