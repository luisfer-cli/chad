import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../models/chess_evaluation.dart';
import '../models/pgn_database.dart';
import '../models/saved_analysis.dart';

/// Local reports are independent from the workspace databases and their PGNs.
class AnalysisArchive {
  AnalysisArchive({DatabaseFactory? factory, Future<String> Function()? databasePath})
    : _factory = factory, _databasePath = databasePath ?? _defaultPath;

  static final instance = AnalysisArchive();
  final DatabaseFactory? _factory;
  final Future<String> Function() _databasePath;
  final _revision = ValueNotifier<int>(0);
  Future<Database>? _opening;

  ValueListenable<int> get revision => _revision;

  static Future<String> _defaultPath() async => path.join(await getDatabasesPath(), 'chad_analyses.db');

  Future<Database> _open() async {
    try {
      final filename = await _databasePath();
      return await (_factory ?? databaseFactory).openDatabase(filename,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, _) => db.execute('''
          CREATE TABLE reports (
            id INTEGER PRIMARY KEY,
            title TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            speed TEXT NOT NULL,
            source TEXT NOT NULL,
            evaluations TEXT NOT NULL
          )
        ''')));
    } catch (_) {
      _opening = null;
      rethrow;
    }
  }

  Future<Database> get _db => _opening ??= _open();

  Future<void> close() async {
    final opening = _opening;
    _opening = null;
    if (opening != null) await (await opening).close();
  }

  Future<int> save(PgnGame game, FullGameSpeed speed, List<FullGameEvaluation> evaluations) async {
    final db = await _db;
    final id = await db.insert('reports', {
      'title': '${game.white} – ${game.black}',
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'speed': speed.name,
      'source': _sourceJson(game),
      'evaluations': jsonEncode([
        for (final item in evaluations) {
          if (item.score case final score?) ...{'value': score.value, 'mate': score.mate},
          'depth': item.depth,
          'pv': item.pv,
        },
      ]),
    });
    _revision.value++;
    return id;
  }

  Future<List<SavedAnalysisSummary>> summaries() async {
    final db = await _db;
    final rows = await db.query('reports', columns: ['id', 'title', 'created_at', 'speed'], orderBy: 'id DESC');
    return rows.map(_summary).toList(growable: false);
  }

  Future<SavedAnalysis> read(int id) async {
    final db = await _db;
    final rows = await db.query('reports', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) throw StateError('Análisis no encontrado');
    return _decode(rows.single);
  }

  Future<SavedAnalysis?> latestFor(PgnGame game) async {
    final db = await _db;
    final rows = await db.query('reports', where: 'source = ?', whereArgs: [_sourceJson(game)],
      orderBy: 'id DESC', limit: 1);
    return rows.isEmpty ? null : _decode(rows.single);
  }

  static String _sourceJson(PgnGame game) => jsonEncode({'raw': game.raw, 'moves': game.moves, 'tags': game.tags});

  static SavedAnalysis _decode(Map<String, Object?> row) {
    final source = jsonDecode(row['source'] as String) as Map<String, dynamic>;
    final game = PgnGame(raw: source['raw'] as String, moves: source['moves'] as String,
      tags: Map<String, String>.unmodifiable(Map<String, String>.from(source['tags'] as Map)));
    final scores = jsonDecode(row['evaluations'] as String) as List<dynamic>;
    return SavedAnalysis(summary: _summary(row), game: game, evaluations: List.unmodifiable(scores.map(_decodeScore)));
  }

  static SavedAnalysisSummary _summary(Map<String, Object?> row) => SavedAnalysisSummary(
    id: row['id'] as int, title: row['title'] as String,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    speed: FullGameSpeed.values.byName(row['speed'] as String),
  );

  static FullGameEvaluation _decodeScore(Object? item) {
    final json = item as Map<String, dynamic>;
    final value = json['value'] as int?;
    return (score: value == null ? null : ChessEvaluation.fromEngine(
      score: value, mate: json['mate'] as bool, whiteToMove: true),
      depth: json['depth'] as int, pv: List<String>.unmodifiable((json['pv'] as List<dynamic>).cast<String>()));
  }
}
