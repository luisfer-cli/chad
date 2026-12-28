import 'chess_evaluation.dart';
import 'pgn_database.dart';

typedef FullGameEvaluation = ({ChessEvaluation? score, int depth, List<String> pv});

enum FullGameSpeed {
  quick('Rápido', 30000),
  balanced('Equilibrado', 100000),
  deep('Profundo', 300000);

  const FullGameSpeed(this.label, this.nodes);
  final String label;
  final int nodes;
}

class SavedAnalysisSummary {
  const SavedAnalysisSummary({required this.id, required this.title, required this.speed, required this.createdAt});
  final int id;
  final String title;
  final FullGameSpeed speed;
  final DateTime createdAt;
}

class SavedAnalysis {
  const SavedAnalysis({required this.summary, required this.game, required this.evaluations});
  final SavedAnalysisSummary summary;
  final PgnGame game;
  final List<FullGameEvaluation> evaluations;
}
