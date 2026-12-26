import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/pgn_database.dart';

/// The last reviewed game and position, scoped to a database path.
class ReviewProgress {
  const ReviewProgress(this.index, this.fen);
  final int index;
  final String? fen;

  static Future<void> _pending = Future.value();

  static String _key(String path) => 'review_progress_${Uri.encodeComponent(path)}';

  // Stable across processes, unlike String.hashCode.
  static String _fingerprint(String text) {
    var hash = 2166136261;
    for (final byte in utf8.encode(text)) {
      hash = ((hash ^ byte) * 16777619) & 0xffffffff;
    }
    return '$hash:${text.length}';
  }

  static Future<void> save(PgnDatabase database, int index, String? fen) {
    if (index < 0 || index >= database.games.length) return Future.value();
    final value = jsonEncode({'index': index, 'fen': fen,
      'game': _fingerprint(database.games[index].raw)});
    final write = _pending.catchError((Object _) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key(database.path), value);
    });
    _pending = write;
    return write;
  }

  static Future<ReviewProgress?> load(PgnDatabase database) async {
    await _pending.catchError((Object _) {});
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_key(database.path));
    if (value == null) return null;
    try {
      final data = jsonDecode(value) as Map<String, dynamic>;
      final index = data['index'] as int;
      final fingerprint = data['game'] as String;
      final fen = data['fen'] as String?;
      if (index >= 0 && index < database.games.length &&
          _fingerprint(database.games[index].raw) == fingerprint) {
        return ReviewProgress(index, fen);
      }
      final matches = <int>[];
      for (var i = 0; i < database.games.length; i++) {
        if (_fingerprint(database.games[i].raw) == fingerprint) matches.add(i);
      }
      return matches.length == 1 ? ReviewProgress(matches.single, fen) : null;
    } catch (_) {
      return null;
    }
  }
}
