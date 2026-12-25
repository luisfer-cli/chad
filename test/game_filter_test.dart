import 'package:chad/models/game_filter.dart';
import 'package:chad/models/pgn_database.dart';
import 'package:chad/services/saved_game_filters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const raw = '[Event "Campeonato"]\n[Site "Madrid"]\n[Date "2024.03.04"]\n'
      '[Round "5"]\n[White "Ana"]\n[Black "Luis"]\n[WhiteElo "2200"]\n'
      '[BlackElo "1900"]\n[ECO "C20"]\n[Result "1-0"]\n\n1. e4 {nota} e5 2. Nf3 1-0';
  final game = PgnGame.parseAll(raw).single;

  test('combina metadatos, rangos, anotaciones y secuencia principal', () {
    const filter = GameFilter(white: 'ana', black: 'lui', event: 'campe', site: 'madrid',
      round: '5', eco: 'c2', result: '1-0', yearFrom: 2020, yearTo: 2025,
      eloFrom: 2100, eloTo: 2300, movesFrom: 2, movesTo: 2,
      sequence: 'e4 e5 Nf3', annotatedOnly: true);
    expect(filter.matches(game), isTrue);
    expect(GameFilter.fromJson(filter.toJson()).matches(game), isTrue);
    expect(const GameFilter(eloFrom: 2250).matches(game), isFalse);
    expect(const GameFilter(yearTo: 2023).matches(game), isFalse);
    expect(const GameFilter(dateFrom: '2024.03.01', dateTo: '2024.03.10').matches(game), isTrue);
    expect(const GameFilter(dateFrom: '2024.03.05').matches(game), isFalse);
    expect(isCompletePgnDate('2024.02.29'), isTrue);
    expect(isCompletePgnDate('2023.02.29'), isFalse);
    expect(const GameFilter(sequence: 'e4 d5').matches(game), isFalse);
    expect(const GameFilter(result: '0-1').matches(game), isFalse);
  });

  test('encuentra secuencias en variantes y comprueba material', () {
    final withVariation = PgnGame.parseAll('[Event "Variante"]\n\n1. e4 e5 (1... c5 2. Nf3 d6) 2. Nf3 *').single;
    expect(const GameFilter(sequence: 'c5 Nf3 d6', material: 'Qq').matches(withVariation), isTrue);
    expect(const GameFilter(sequence: 'c5 Nf3 e5').matches(withVariation), isFalse);
    expect(const GameFilter(material: 'QQ').matches(withVariation), isFalse);
  });

  test('filtra etiquetas del PGN por nombre completo', () {
    final tagged = PgnGame.parseAll('[Event "Estudio"]\n[CHADTags "Trabajo, Finales"]\n\n1. e4 *').single;
    expect(const GameFilter(label: 'trabajo').matches(tagged), isTrue);
    expect(const GameFilter(label: 'fin').matches(tagged), isFalse);
    expect(const GameFilter(label: 'Finales').matches(tagged), isTrue);
  });

  test('los datos desconocidos no satisfacen rangos numéricos', () {
    final unknown = PgnGame.parseAll('[Event "?"]\n[Date "????.??.??"]\n\n1. e4 *').single;
    expect(const GameFilter(yearFrom: 2000).matches(unknown), isFalse);
    expect(const GameFilter(eloFrom: 1000).matches(unknown), isFalse);
    expect(const GameFilter(annotatedOnly: true).matches(unknown), isFalse);
  });

  test('guarda y restaura criterios, consulta, posición y orden', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SavedGameFilters();
    const fen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    await store.save([const SavedGameFilter(name: 'Mis partidas', filter: GameFilter(white: 'Ana'),
      query: 'Madrid', sort: 'date', fen: fen)]);
    final saved = (await store.load()).single;
    expect(saved.name, 'Mis partidas');
    expect(saved.filter.white, 'Ana');
    expect(saved.query, 'Madrid');
    expect(saved.sort, 'date');
    expect(saved.fen, fen);
  });
}
