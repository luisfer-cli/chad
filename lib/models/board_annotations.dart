import 'package:dartchess/dartchess.dart' as chess;

/// Reads and updates only standard PGN graphical directives, leaving prose and
/// unknown commands untouched. Each list belongs to a single PGN position.
class BoardAnnotations {
  static final _directive = RegExp(r'\[%(cal|csl)\s+([^\]]+)\]', caseSensitive: false);
  static final _arrow = RegExp(r'^[RGYB][a-h][1-8][a-h][1-8]$');
  static final _square = RegExp(r'^[RGYB][a-h][1-8]$');

  static List<chess.PgnCommentShape> read(Iterable<String> comments) {
    final shapes = <chess.PgnCommentShape>[];
    for (final comment in comments) {
      for (final match in _directive.allMatches(comment)) {
        final arrow = match.group(1)!.toLowerCase() == 'cal';
        for (final item in match.group(2)!.split(',')) {
          final token = item.trim();
          if ((arrow ? _arrow : _square).hasMatch(token)) {
            final shape = chess.PgnCommentShape.fromPgn(token);
            if (shape != null) shapes.add(shape);
          }
        }
      }
    }
    return shapes;
  }

  /// Toggle a shape without rewriting unrelated comment content or commands.
  static List<String> toggle(List<String> comments, chess.PgnCommentShape shape) {
    final exists = read(comments).contains(shape);
    if (!exists) {
      final command = shape.from == shape.to ? 'csl' : 'cal';
      return [...comments, '[%$command $shape]'];
    }
    final kind = shape.from == shape.to ? 'csl' : 'cal';
    final token = shape.toString();
    return comments.map((comment) => comment.replaceAllMapped(_directive, (match) {
      if (match.group(1)!.toLowerCase() != kind) return match.group(0)!;
      final entries = match.group(2)!.split(',');
      if (!entries.any((entry) => entry.trim() == token)) return match.group(0)!;
      entries.removeWhere((entry) => entry.trim() == token);
      return entries.isEmpty ? '' : '[%${match.group(1)} ${entries.join(',')}]';
    })).where((comment) => comment.trim().isNotEmpty).toList();
  }
}
