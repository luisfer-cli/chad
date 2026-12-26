import 'dart:convert';
import 'dart:io';

import 'package:chad/services/profile_games_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;
  late ProfileGamesClient client;
  late Uri base;
  final requests = <String>[];
  const game1 = '[Event "Uno"]\n\n1. e4 *';
  const game2 = '[Event "Dos"]\n\n1. d4 *';

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((request) async {
      requests.add(request.uri.toString());
      final path = request.uri.path;
      if (path == '/api/games/user/alice') {
        request.response.write(request.uri.queryParameters['max'] == '1' ? game1 : '$game1\n\n$game2\n');
      } else if (path == '/pub/player/alice/games/archives') {
        request.response.write(jsonEncode({'archives': [
          '$base/pub/player/alice/games/2024/01', '$base/pub/player/alice/games/2024/02',
        ]}));
      } else if (path == '/pub/player/alice/games/2024/02') {
        request.response.write(jsonEncode({'games': [
          {'end_time': 200, 'pgn': game2}, {'end_time': 100, 'pgn': game1},
        ]}));
      } else if (path == '/pub/player/alice/games/2024/01/pgn') {
        request.response.write(game1);
      } else if (path == '/pub/player/alice/games/2024/02/pgn') {
        request.response.write(game2);
      } else if (path == '/pub/player/empty/games/archives') {
        request.response.write(jsonEncode({'archives': [
          '$base/pub/player/empty/games/2024/01', '$base/pub/player/empty/games/2024/02',
        ]}));
      } else if (path == '/pub/player/empty/games/2024/02') {
        request.response.write(jsonEncode({'games': []}));
      } else if (path == '/pub/player/empty/games/2024/01') {
        request.response.write(jsonEncode({'games': [{'end_time': 10, 'pgn': game1}]}));
      } else if (path == '/pub/player/evil/games/archives') {
        request.response.write(jsonEncode({'archives': ['https://elsewhere.invalid/secret']}));
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });
    final http = HttpClient()..findProxy = (_) => 'DIRECT';
    client = ProfileGamesClient(client: http, lichessBase: base, chessComBase: base);
  });

  tearDown(() async { client.close(); await server.close(force: true); });

  test('descarga la exportación completa de Lichess sin límite max', () async {
    final pgn = await client.lichess('alice');
    expect(pgn, contains(game1));
    expect(pgn, contains(game2));
    expect(Uri.parse(requests.single).queryParameters.containsKey('max'), isFalse);
  });

  test('solicita solo la última partida de Lichess', () async {
    expect(await client.lichess('alice', latestOnly: true), game1);
    expect(Uri.parse(requests.single).queryParameters['max'], '1');
  });

  test('selecciona por fecha la última partida de Chess.com', () async {
    expect(await client.latestChessCom('alice'), game2);
    expect(requests, ['/pub/player/alice/games/archives', '/pub/player/alice/games/2024/02']);
  });

  test('busca en meses anteriores si el último archivo está vacío', () async {
    expect(await client.latestChessCom('empty'), game1);
    expect(requests.last, '/pub/player/empty/games/2024/01');
  });

  test('descarga todos los meses de Chess.com de forma secuencial', () async {
    final progress = <(int, int)>[];
    final pgn = await client.chessCom('Alice', onProgress: (done, total) => progress.add((done, total)));
    expect(pgn, contains(game1));
    expect(pgn, contains(game2));
    expect(progress, [(1, 2), (2, 2)]);
    expect(requests, ['/pub/player/alice/games/archives', '/pub/player/alice/games/2024/01/pgn',
      '/pub/player/alice/games/2024/02/pgn']);
  });

  test('rechaza enlaces externos y usuarios inválidos', () async {
    await expectLater(client.chessCom('evil'), throwsA(isA<ProfileDownloadException>()));
    await expectLater(client.lichess('../admin'), throwsA(isA<ProfileDownloadException>()));
    expect(requests, ['/pub/player/evil/games/archives']);
  });

  test('distingue usuario inexistente', () async {
    await expectLater(client.lichess('missing'), throwsA(isA<ProfileDownloadException>()
      .having((error) => error.failure, 'failure', ProfileDownloadFailure.notFound)));
  });
}
