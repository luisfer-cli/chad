import 'package:chad/features/profile/profile_screen.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/database_store.dart';
import 'package:chad/services/profile_games_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeClient extends ProfileGamesClient {
  _FakeClient({this.failLichess = false});
  final bool failLichess;
  final calls = <String>[];
  @override
  Future<String> lichess(String username, {bool latestOnly = false}) async {
    calls.add('lichess:$username');
    if (failLichess) throw const ProfileDownloadException(ProfileDownloadFailure.notFound);
    return '[Event "Lichess"]\n\n1. e4 *';
  }
  @override
  Future<String> chessCom(String username, {void Function(int, int)? onProgress}) async {
    calls.add('chess:$username');
    onProgress?.call(1, 1);
    return '[Event "Chess.com"]\n\n1. d4 *';
  }
}

class _FakeStore extends DatabaseStore {
  final names = <String>[];
  @override
  Future<RecentDatabase> importWorkspaceText(String requestedName, String source) async {
    names.add(requestedName);
    return RecentDatabase(name: requestedName, path: '/$requestedName.chad',
      isNative: true, gameCount: PgnGame.parseAll(source).length);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('guarda y recupera los dos usuarios del perfil', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Alice');
    await tester.enterText(find.byType(TextFormField).at(1), 'Bob_123');
    await tester.tap(find.byTooltip('Guardar perfil'));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('profile_lichess_username'), 'Alice');
    expect(prefs.getString('profile_chesscom_username'), 'Bob_123');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Bob_123'), findsOneWidget);
  });

  testWidgets('descarga ambas cuentas en bases separadas', (tester) async {
    final client = _FakeClient();
    final store = _FakeStore();
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(client: client, store: store)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Alice');
    await tester.enterText(find.byType(TextFormField).at(1), 'Bob');
    await tester.tap(find.text('Descargar'));
    await tester.pumpAndSettle();
    expect(client.calls, ['lichess:Alice', 'chess:Bob']);
    expect(store.names, ['lichess_Alice', 'chesscom_Bob']);
    expect(find.text('lichess_Alice'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('chesscom_Bob'), 200,
      scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    expect(find.text('chesscom_Bob'), findsOneWidget);
  });

  testWidgets('un fallo de una plataforma no impide descargar la otra', (tester) async {
    final client = _FakeClient(failLichess: true);
    final store = _FakeStore();
    await tester.pumpWidget(MaterialApp(home: ProfileScreen(client: client, store: store)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Alice');
    await tester.enterText(find.byType(TextFormField).at(1), 'Bob');
    await tester.tap(find.text('Descargar'));
    await tester.pumpAndSettle();
    expect(client.calls, ['lichess:Alice', 'chess:Bob']);
    expect(store.names, ['chesscom_Bob']);
    expect(find.text('Lichess: No se encontró el usuario.'), findsOneWidget);
  });

  testWidgets('valida nombres antes de solicitar partidas', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '../incorrecto');
    await tester.tap(find.text('Descargar'));
    await tester.pumpAndSettle();
    expect(find.text('Usa entre 2 y 30 letras, números, guiones o guiones bajos.'), findsOneWidget);
  });
}
