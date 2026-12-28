import 'package:dartchess/dartchess.dart' as chess;

import '../models/pgn_database.dart';
import 'full_game_analysis.dart';

class DuplicateMergePreview {
  const DuplicateMergePreview({required this.pgn, required this.comments, required this.variations,
    required this.addedNags, required this.keptHeaders});
  final String pgn;
  final List<String> comments, variations, keptHeaders;
  final int addedNags;

  /// Only merge confirmed copies: same players, same starting position and
  /// same legal main line. Known conflicting game identifiers are rejected.
  static DuplicateMergePreview? create(PgnGame keeper, PgnGame duplicate) {
    final first = FullGameAnalysisPlan.fromGame(keeper);
    final second = FullGameAnalysisPlan.fromGame(duplicate);
    bool known(String? text) => text != null && text.trim().isNotEmpty && text.replaceAll(RegExp(r'[?.\s]'), '').isNotEmpty;
    if (!first.sameLineAs(second) || keeper.white.trim().toLowerCase() != duplicate.white.trim().toLowerCase() ||
        keeper.black.trim().toLowerCase() != duplicate.black.trim().toLowerCase() ||
        (keeper.result != '*' && duplicate.result != '*' && keeper.result != duplicate.result)) return null;
    for (final tag in ['Date', 'Event', 'Site', 'Round', 'GameId']) {
      final a = keeper.tags[tag], b = duplicate.tags[tag];
      if (known(a) && known(b) && a != b) return null;
    }
    final a = chess.PgnGame.parsePgn(keeper.raw), b = chess.PgnGame.parsePgn(duplicate.raw);
    final headers = Map<String, String>.of(a.headers);
    final conflicts = <String>[];
    for (final entry in duplicate.tags.entries) {
      if (const {'Result', 'SetUp', 'FEN', 'CHADTags'}.contains(entry.key)) continue;
      final current = headers[entry.key];
      if (!known(current)) { headers[entry.key] = entry.value; }
      else if (known(entry.value) && current != entry.value) { conflicts.add(entry.key); }
    }
    final tags = <String>{
      for (final pgn in [keeper, duplicate])
        ...?pgn.tags['CHADTags']?.split(',').map((tag) => tag.trim()).where((tag) => tag.isNotEmpty),
    };
    if (tags.isNotEmpty) headers['CHADTags'] = tags.join(', ');
    headers['Result'] = keeper.result == '*' ? duplicate.result : keeper.result;
    final changes = _MergeChanges();
    final comments = changes.combineComments(a.comments, b.comments, 'Inicio');
    changes.merge(a.moves, b.moves, first.steps.first.position, 'Inicio', false);
    final merged = chess.PgnGame(headers: headers, moves: a.moves, comments: comments ?? const []);
    return DuplicateMergePreview(pgn: merged.makePgn(), comments: List.unmodifiable(changes.comments),
      variations: List.unmodifiable(changes.variations), addedNags: changes.nags,
      keptHeaders: List.unmodifiable(conflicts));
  }
}

class _MergeChanges {
  final comments = <String>[];
  final variations = <String>[];
  int nags = 0;

  List<String>? combineComments(List<String>? target, List<String>? source, String label) {
    if (source == null || source.isEmpty) return target;
    final merged = {...?target};
    for (final note in source) {
      if (merged.add(note)) comments.add('$label: $note');
    }
    return merged.toList();
  }

  void merge(chess.PgnNode<chess.PgnNodeData> target, chess.PgnNode<chess.PgnNodeData> source,
      chess.Position position, String previous, bool newBranch) {
    for (final (index, child) in source.children.indexed) {
      final move = position.parseSan(child.data.san);
      if (move == null || !position.isLegal(move)) throw const FormatException('Variante ilegal');
      final uci = position.normalizeMove(move).uci;
      final existing = target.children.where((candidate) {
        final candidateMove = position.parseSan(candidate.data.san);
        return candidateMove != null && position.normalizeMove(candidateMove).uci == uci;
      }).firstOrNull;
      final next = existing ?? chess.PgnChildNode(chess.PgnNodeData(san: child.data.san));
      final label = '${position.fen.split(' ').last}${position.turn == chess.Side.white ? '.' : '...'} ${child.data.san}';
      if (existing == null) {
        target.children.add(next);
        if (!newBranch || index > 0) {
          final continuation = [label, ...child.mainline().map((move) => move.san)].join(' ');
          variations.add('$previous → $continuation');
        }
      }
      next.data.comments = combineComments(next.data.comments, child.data.comments, label);
      next.data.startingComments = combineComments(next.data.startingComments, child.data.startingComments, label);
      if (child.data.nags case final sourceNags?) {
        final merged = {...?next.data.nags};
        for (final nag in sourceNags) { if (merged.add(nag)) nags++; }
        next.data.nags = merged.toList();
      }
      merge(next, child, position.play(move), label, existing == null);
    }
  }
}