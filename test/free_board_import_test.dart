import 'package:chad/features/board/free_board_screen.dart';
import 'package:chad/services/profile_games_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LastGameClient extends ProfileGamesClient {
  final calls = <String>[];
  @override
  Future<String> lichess(String username, {bool latestOnly = false}) async {
    calls.add('lichess:$username:$latestOnly');
    return '[Event "Lichess"]\n\n1. e4 e5 *';
  }
  @override
  Future<String?> latestChessCom(String username) async {
    calls.add('chess:$username');
    return '[Event "Chess"]\n\n1. d4 d5 *';
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('importa PGN del portapapeles y pide confirmación antes de reemplazarlo', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': '[Event "Copia"]\n\n1. d4 d5 *'};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: FreeBoardScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('e2, peón blanco'));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('e4, vacía, destino legal'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Importar al tablero'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Portapapeles (PGN o FEN)'));
    await tester.pumpAndSettle();
    expect(find.text('¿Reemplazar el análisis?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsOneWidget);
    await tester.tap(find.byTooltip('Importar al tablero'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Portapapeles (PGN o FEN)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reemplazar'));
    await tester.pumpAndSettle();
    expect(find.text('1. d4'), findsOneWidget);
    expect(find.text('1. e4'), findsNothing);
  });

  testWidgets('usa los nombres configurados y la última partida de cada servicio', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({'profile_lichess_username': 'Alice', 'profile_chesscom_username': 'Bob'});
    final client = _LastGameClient();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FreeBoardScreen(createProfileClient: () => client))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Importar al tablero'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Última partida de Lichess'));
    await tester.pumpAndSettle();
    expect(find.text('1. e4'), findsOneWidget);
    await tester.tap(find.byTooltip('Importar al tablero'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Última partida de Chess.com'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reemplazar'));
    await tester.pumpAndSettle();
    expect(find.text('1. d4'), findsOneWidget);
    expect(client.calls, ['lichess:Alice:true', 'chess:Bob']);
  });
}
