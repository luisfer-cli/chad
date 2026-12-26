import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Public game exports; never requests passwords or authentication tokens.
class ProfileGamesClient {
  ProfileGamesClient({HttpClient? client, Uri? lichessBase, Uri? chessComBase})
      : _client = client ?? HttpClient(),
        _lichess = lichessBase ?? Uri.parse('https://lichess.org'),
        _chessCom = chessComBase ?? Uri.parse('https://api.chess.com');
  final HttpClient _client;
  final Uri _lichess, _chessCom;

  static bool validUsername(String name) => RegExp(r'^[A-Za-z0-9_-]{2,30}$').hasMatch(name.trim());

  Future<String> _get(Uri uri, String accept) async {
    final request = await _client.getUrl(uri).timeout(const Duration(seconds: 30));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, 'CHAD/0.1 (+https://github.com/luisfer-cli/chad)');
    request.headers.set(HttpHeaders.acceptHeader, accept);
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw ProfileDownloadException(response.statusCode == 404 ? ProfileDownloadFailure.notFound :
        response.statusCode == 429 ? ProfileDownloadFailure.rateLimited : ProfileDownloadFailure.server);
    }
    return response.timeout(const Duration(seconds: 45)).transform(utf8.decoder).join();
  }

  Future<String> lichess(String username, {bool latestOnly = false}) async {
    final name = username.trim();
    if (!validUsername(name)) throw const ProfileDownloadException(ProfileDownloadFailure.invalidUser);
    final uri = _lichess.replace(path: '/api/games/user/$name', queryParameters: {
      'clocks': 'true', 'evals': 'true', 'opening': 'true',
      if (latestOnly) 'max': '1',
    });
    return _get(uri, 'application/x-chess-pgn');
  }

  Future<List<Uri>> _chessComArchives(String username) async {
    final name = username.trim().toLowerCase();
    if (!validUsername(name)) throw const ProfileDownloadException(ProfileDownloadFailure.invalidUser);
    final index = _chessCom.replace(path: '/pub/player/$name/games/archives');
    final decoded = jsonDecode(await _get(index, 'application/json'));
    if (decoded is! Map || decoded['archives'] is! List) {
      throw const ProfileDownloadException(ProfileDownloadFailure.invalidResponse);
    }
    final expected = RegExp('^/pub/player/${RegExp.escape(name)}/games/[0-9]{4}/(0[1-9]|1[0-2])\$');
    final archives = <Uri>[];
    for (final value in decoded['archives'] as List) {
      if (value is! String) throw const ProfileDownloadException(ProfileDownloadFailure.invalidResponse);
      final uri = Uri.tryParse(value);
      if (uri == null || uri.scheme != _chessCom.scheme || uri.host != _chessCom.host ||
          uri.port != _chessCom.port || uri.hasQuery || uri.hasFragment ||
          !expected.hasMatch(uri.path.toLowerCase())) {
        throw const ProfileDownloadException(ProfileDownloadFailure.invalidResponse);
      }
      archives.add(uri);
    }
    return archives;
  }

  /// Finds the newest completed game by end_time, checking empty recent months.
  Future<String?> latestChessCom(String username) async {
    final archives = await _chessComArchives(username);
    archives.sort((a, b) => b.path.compareTo(a.path));
    for (final archive in archives) {
      final decoded = jsonDecode(await _get(archive, 'application/json'));
      if (decoded is! Map || decoded['games'] is! List) {
        throw const ProfileDownloadException(ProfileDownloadFailure.invalidResponse);
      }
      final games = decoded['games'] as List;
      if (games.isEmpty) continue;
      String? latest;
      int? latestTime;
      for (final game in games) {
        if (game is! Map || game['end_time'] is! int || game['pgn'] is! String ||
            (game['pgn'] as String).trim().isEmpty) {
          throw const ProfileDownloadException(ProfileDownloadFailure.invalidResponse);
        }
        final time = game['end_time'] as int;
        if (latestTime == null || time > latestTime) {
          latestTime = time;
          latest = game['pgn'] as String;
        }
      }
      return latest;
    }
    return null;
  }

  Future<String> chessCom(String username, {void Function(int, int)? onProgress}) async {
    final urls = await _chessComArchives(username);
    final pgn = StringBuffer();
    for (var i = 0; i < urls.length; i++) {
      final uri = urls[i];
      final month = await _get(uri.replace(path: '${uri.path}/pgn'), 'application/x-chess-pgn');
      if (month.trim().isNotEmpty) pgn.writeln('${month.trim()}\n');
      onProgress?.call(i + 1, urls.length);
    }
    return pgn.toString();
  }

  void close() => _client.close(force: true);
}

enum ProfileDownloadFailure { invalidUser, notFound, rateLimited, invalidResponse, server }

class ProfileDownloadException implements Exception {
  const ProfileDownloadException(this.failure);
  final ProfileDownloadFailure failure;
}
