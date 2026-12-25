import 'package:dartchess/dartchess.dart' as chess;

import 'pgn_database.dart';

bool isCompletePgnDate(String value) {
  if (!RegExp(r'^\d{4}\.\d{2}\.\d{2}$').hasMatch(value)) return false;
  final parts = value.split('.').map(int.parse).toList();
  if (parts[0] < 1 || parts[1] < 1 || parts[1] > 12 || parts[2] < 1 || parts[2] > 31) return false;
  final date = DateTime.utc(parts[0], parts[1], parts[2]);
  return date.year == parts[0] && date.month == parts[1] && date.day == parts[2];
}

/// Optional criteria are combined with AND. Elo matches either player.
class GameFilter {
  const GameFilter({this.white = '', this.black = '', this.event = '', this.site = '',
    this.round = '', this.eco = '', this.result = '', this.yearFrom, this.yearTo,
    this.eloFrom, this.eloTo, this.movesFrom, this.movesTo, this.sequence = '',
    this.material = '', this.label = '', this.dateFrom = '', this.dateTo = '', this.annotatedOnly = false});

  final String white, black, event, site, round, eco, result, sequence, material, label, dateFrom, dateTo;
  final int? yearFrom, yearTo, eloFrom, eloTo, movesFrom, movesTo;
  final bool annotatedOnly;

  Map<String, Object?> toJson() => {
    'white': white, 'black': black, 'event': event, 'site': site, 'round': round, 'eco': eco,
    'result': result, 'sequence': sequence, 'material': material, 'label': label,
    'dateFrom': dateFrom, 'dateTo': dateTo, 'yearFrom': yearFrom, 'yearTo': yearTo,
    'eloFrom': eloFrom, 'eloTo': eloTo, 'movesFrom': movesFrom, 'movesTo': movesTo,
    'annotatedOnly': annotatedOnly,
  };

  factory GameFilter.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key] is String ? json[key] as String : '';
    int? number(String key) => json[key] is int ? json[key] as int : null;
    final result = text('result');
    return GameFilter(white: text('white'), black: text('black'), event: text('event'),
      site: text('site'), round: text('round'), eco: text('eco'),
      result: ['', '1-0', '0-1', '1/2-1/2', '*'].contains(result) ? result : '',
      sequence: text('sequence'), material: text('material'), label: text('label'),
      dateFrom: text('dateFrom'), dateTo: text('dateTo'),
      yearFrom: number('yearFrom'), yearTo: number('yearTo'),
      eloFrom: number('eloFrom'), eloTo: number('eloTo'), movesFrom: number('movesFrom'),
      movesTo: number('movesTo'), annotatedOnly: json['annotatedOnly'] == true);
  }

  bool get active => white.isNotEmpty || black.isNotEmpty || event.isNotEmpty || site.isNotEmpty ||
      round.isNotEmpty || eco.isNotEmpty || result.isNotEmpty || sequence.isNotEmpty || material.isNotEmpty || label.isNotEmpty ||
      yearFrom != null || yearTo != null || dateFrom.isNotEmpty || dateTo.isNotEmpty || eloFrom != null || eloTo != null ||
      movesFrom != null || movesTo != null || annotatedOnly;

  bool matches(PgnGame game) {
    bool contains(String? field, String query) => query.isEmpty ||
        (field ?? '').toLowerCase().contains(query.toLowerCase());
    if (!contains(game.white, white) || !contains(game.black, black) ||
        !contains(game.event, event) || !contains(game.tags['Site'], site) ||
        !contains(game.tags['Round'], round) || !contains(game.tags['ECO'], eco) ||
        (result.isNotEmpty && game.result != result)) return false;
    if (label.isNotEmpty && !(game.tags['CHADTags'] ?? '').split(',')
        .any((item) => item.trim().toLowerCase() == label.trim().toLowerCase())) return false;
    if (dateFrom.isNotEmpty || dateTo.isNotEmpty) {
      final date = game.tags['Date'] ?? '';
      if (!isCompletePgnDate(date) || (dateFrom.isNotEmpty && date.compareTo(dateFrom) < 0) ||
          (dateTo.isNotEmpty && date.compareTo(dateTo) > 0)) return false;
    }
    if (yearFrom != null || yearTo != null) {
      final year = int.tryParse((game.tags['Date'] ?? '').split('.').first);
      if (year == null || (yearFrom != null && year < yearFrom!) ||
          (yearTo != null && year > yearTo!)) return false;
    }
    if (eloFrom != null || eloTo != null) {
      final ratings = [int.tryParse(game.tags['WhiteElo'] ?? ''), int.tryParse(game.tags['BlackElo'] ?? '')];
      if (!ratings.any((rating) => rating != null &&
          (eloFrom == null || rating >= eloFrom!) && (eloTo == null || rating <= eloTo!))) return false;
    }
    if (annotatedOnly && !RegExp(r'\{|;|\$\d+|[%!?]').hasMatch(game.raw.replaceAll(RegExp(r'^\[.*\]$', multiLine: true), ''))) {
      return false;
    }
    if (movesFrom != null || movesTo != null || sequence.isNotEmpty || material.isNotEmpty) {
      try {
        final parsed = chess.PgnGame.parsePgn(game.raw);
        final moves = parsed.moves.mainline().map((node) => node.san).toList();
        // PGN move numbers count pairs of half-moves.
        final count = (moves.length + 1) ~/ 2;
        if ((movesFrom != null && count < movesFrom!) || (movesTo != null && count > movesTo!)) return false;
        if (sequence.isNotEmpty || material.isNotEmpty) {
          final query = sequence.trim().toLowerCase().split(RegExp(r'\s+'));
          final pattern = sequence.trim().isEmpty ? <String>[] : query;
          final prefix = List<int>.filled(pattern.length, 0);
          for (var i = 1, j = 0; i < pattern.length; i++) {
            while (j > 0 && pattern[i] != pattern[j]) { j = prefix[j - 1]; }
            if (pattern[i] == pattern[j]) j++;
            prefix[i] = j;
          }
          bool hasMaterial(chess.Position position) {
            final counts = <String, int>{};
            for (var i = 0; i < 64; i++) {
              final piece = position.board.pieceAt(chess.Square(i));
              if (piece != null) counts[piece.fenChar] = (counts[piece.fenChar] ?? 0) + 1;
            }
            for (final piece in material.split('')) {
              final count = counts[piece] ?? 0;
              if (count == 0) return false;
              counts[piece] = count - 1;
            }
            return true;
          }
          var foundSequence = pattern.isEmpty;
          var foundMaterial = material.isEmpty;
          final initial = chess.PgnGame.startingPosition(parsed.headers);
          final pending = <(chess.Position, chess.PgnNode<chess.PgnNodeData>, int)>[(initial, parsed.moves, 0)];
          while (pending.isNotEmpty && !(foundSequence && foundMaterial)) {
            final (position, node, progress) = pending.removeLast();
            if (!foundMaterial && hasMaterial(position)) foundMaterial = true;
            for (final child in node.children) {
              final move = position.parseSan(child.data.san);
              if (move == null || !position.isLegal(move)) continue;
              var matched = progress;
              if (!foundSequence) {
                final san = child.data.san.toLowerCase();
                while (matched > 0 && pattern[matched] != san) { matched = prefix[matched - 1]; }
                if (pattern[matched] == san) matched++;
                if (matched == pattern.length) { foundSequence = true; matched = 0; }
              }
              pending.add((position.play(move), child, matched));
            }
          }
          if (!foundSequence || !foundMaterial) return false;
        }
      } catch (_) { return false; }
    }
    return true;
  }
}
