import 'package:chad/features/board/chess_board.dart';
import 'package:chad/services/app_settings.dart';
import 'package:chad/theme/app_theme.dart';
import 'package:chad/theme/board_colors.dart';
import 'package:dartchess/dartchess.dart' as chess;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';

void main() {
  chess.Position play(chess.Position position, String uci) => position.play(chess.NormalMove.fromUci(uci));

  Widget board(chess.Position position, {bool reduceMotion = false, bool flipped = false, ValueChanged<int>? onSquare}) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion), child: child!),
    home: Scaffold(body: Center(child: SizedBox(width: 320,
      child: ChessBoard(position: position, onSquare: onSquare, flipped: flipped)))),
  );

  testWidgets('muestra las 32 piezas rellenas del conjunto local', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(board(chess.Chess.initial));
    expect(find.byType(SvgPicture), findsNWidgets(32));
  });

  testWidgets('desplaza la pieza sin bloquear el tablero y termina en la posición real', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final initial = chess.Chess.initial;
    final next = play(initial, 'e2e4');
    int? tapped;
    await tester.pumpWidget(board(initial, onSquare: (value) => tapped = value));
    await tester.pumpWidget(board(next, onSquare: (value) => tapped = value));
    final moving = find.byKey(const ValueKey('piece-motion-e2-e4'));
    expect(moving, findsOneWidget);
    final start = tester.getTopLeft(moving);
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(moving).dy, lessThan(start.dy));
    await tester.tap(find.bySemanticsLabel('e4, peón blanco'));
    expect(tapped, 28);
    await tester.pump(const Duration(milliseconds: 200));
    expect(moving, findsNothing);
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
  });

  testWidgets('la animación sigue la orientación del tablero', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final initial = chess.Chess.initial;
    await tester.pumpWidget(board(initial, flipped: true));
    await tester.pumpWidget(board(play(initial, 'e2e4'), flipped: true));
    final moving = find.byKey(const ValueKey('piece-motion-e2-e4'));
    final start = tester.getTopLeft(moving);
    await tester.pump(const Duration(milliseconds: 90));
    expect(tester.getTopLeft(moving).dy, greaterThan(start.dy));
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('un movimiento nuevo interrumpe el anterior', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final initial = chess.Chess.initial;
    final e4 = play(initial, 'e2e4');
    final e5 = play(e4, 'e7e5');
    await tester.pumpWidget(board(initial));
    await tester.pumpWidget(board(e4));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(board(e5));
    expect(find.byKey(const ValueKey('piece-motion-e2-e4')), findsNothing);
    expect(find.byKey(const ValueKey('piece-motion-e7-e5')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.bySemanticsLabel('e5, peón negro'), findsOneWidget);
  });

  testWidgets('los colores del tablero responden al acento del tema', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget themed(AppAccent accent) => MaterialApp(theme: AppTheme.light(accent),
      home: Scaffold(body: ChessBoard(position: chess.Chess.initial)));
    Color squareColor() {
      final square = find.bySemanticsLabel('a8, torre negra');
      final material = find.descendant(of: square, matching: find.byType(Material)).first;
      return tester.widget<Material>(material).color!;
    }
    await tester.pumpWidget(themed(AppAccent.green));
    final initial = squareColor();
    await tester.pumpWidget(themed(AppAccent.blue));
    await tester.pump(const Duration(milliseconds: 500));
    final blue = squareColor();
    expect(blue, BoardColors.forTheme(AppAccent.blue, Brightness.light).lightSquare);
    expect(blue, isNot(initial));
  });

  testWidgets('respeta la reducción de movimiento', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final initial = chess.Chess.initial;
    await tester.pumpWidget(board(initial, reduceMotion: true));
    await tester.pumpWidget(board(play(initial, 'e2e4'), reduceMotion: true));
    expect(find.byKey(const ValueKey('piece-motion-e2-e4')), findsNothing);
    expect(find.bySemanticsLabel('e4, peón blanco'), findsOneWidget);
  });
}
