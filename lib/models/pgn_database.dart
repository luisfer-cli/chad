String displayGameResult(String result) => result.trim().replaceAll('1/2', '½');

class PgnGame {
  const PgnGame({required this.tags, required this.moves, required this.raw});

  final Map<String, String> tags;
  final String moves;
  final String raw;

  String get white => tags['White'] ?? 'Desconocido';
  String get black => tags['Black'] ?? 'Desconocido';
  static final _resultAtEnd = RegExp(r'(?:^|\s)(1-0|0-1|1/2-1/2|\*)$');
  String get result => tags['Result'] ?? _resultAtEnd.firstMatch(moves)?.group(1) ?? '*';
  String get event => tags['Event'] ?? 'Partida';

  static final _leadingTags = RegExp(r'^(?:[ \t]*\[\w+[ \t]+"[^\r\n]*"\][ \t]*(?:\r?\n|$)(?:[ \t]*\r?\n)*)+');
  String get headerText => _leadingTags.firstMatch(raw)?.group(0) ?? '';
  String get rawMoveText => raw.substring(headerText.length);

  static List<PgnGame> parseAll(String source) {
    final starts = RegExp(r'^\[Event\s+"', multiLine: true).allMatches(source).toList();
    if (starts.isEmpty && source.trim().isEmpty) return const [];
    final chunks = <String>[];
    if (starts.isEmpty) {
      chunks.add(source);
    } else {
      for (var i = 0; i < starts.length; i++) {
        chunks.add(source.substring(starts[i].start,
            i + 1 < starts.length ? starts[i + 1].start : source.length));
      }
    }
    return chunks.map((chunk) {
      final tags = <String, String>{};
      final tagPattern = RegExp(r'^\[(\w+)\s+"(.*)"\]\r?$', multiLine: true);
      for (final match in tagPattern.allMatches(chunk)) {
        tags[match.group(1)!] = match.group(2)!;
      }
      final moves = chunk
          .replaceAll(tagPattern, '')
          .replaceAll(RegExp(r'\{[^}]*\}|;[^\n]*'), ' ')
          .replaceAll(RegExp(r'\([^)]*\)'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      return PgnGame(tags: tags, moves: moves, raw: chunk.trim());
    }).where((game) => game.tags.isNotEmpty || game.moves.isNotEmpty).toList();
  }
}

class PgnDatabase {
  const PgnDatabase({required this.name, required this.path, required this.games});

  final String name;
  final String path;
  final List<PgnGame> games;
}
