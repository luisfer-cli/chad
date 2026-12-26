/// Calculations for a fixed set of problems repeated in progressively shorter rounds.
/// Calendar dates are compared as local dates, independently of daylight saving time.
class WoodpeckerPlan {
  WoodpeckerPlan({required this.problemCount, required this.firstRoundDays,
    required this.round, required this.completed, required this.roundStart}) {
    if (problemCount < 1 || firstRoundDays < 1 || round < 0 ||
        round >= roundDurations(firstRoundDays).length ||
        completed < 0 || completed > problemCount) {
      throw ArgumentError('Plan de entrenamiento no válido');
    }
  }

  final int problemCount;
  final int firstRoundDays;
  final int round;
  final int completed;
  final DateTime roundStart;

  /// Halves upward until the final one-day round: 30, 15, 8, 4, 2, 1.
  static List<int> roundDurations(int firstRoundDays) {
    if (firstRoundDays < 1) throw ArgumentError.value(firstRoundDays, 'firstRoundDays');
    final days = <int>[firstRoundDays];
    while (days.last > 1) {
      days.add((days.last + 1) ~/ 2);
    }
    return List.unmodifiable(days);
  }

  int get duration => roundDurations(firstRoundDays)[round];
  int get remaining => problemCount - completed;
  bool get roundComplete => remaining == 0;
  bool get planComplete => roundComplete && round == roundDurations(firstRoundDays).length - 1;

  static DateTime _date(DateTime value) => DateTime.utc(value.year, value.month, value.day);

  int daysRemaining(DateTime now) {
    final elapsed = _date(now).difference(_date(roundStart)).inDays;
    return (duration - (elapsed < 0 ? 0 : elapsed)).clamp(0, duration).toInt();
  }

  bool isOverdue(DateTime now) => !roundComplete && daysRemaining(now) == 0;

  /// Amount needed today to remain on a uniform calendar schedule.
  int dueToday(DateTime now) {
    if (roundComplete) return 0;
    final days = daysRemaining(now);
    if (days == 0) return remaining;
    final elapsedIncludingToday = duration - days + 1;
    final expected = (problemCount * elapsedIncludingToday + duration - 1) ~/ duration;
    return (expected - completed).clamp(0, remaining).toInt();
  }

  /// Problems per remaining day; after the deadline, shows everything outstanding.
  int dailyTarget(DateTime now) {
    if (remaining == 0) return 0;
    final days = daysRemaining(now);
    return days == 0 ? remaining : (remaining + days - 1) ~/ days;
  }

  WoodpeckerPlan recordCompletion() {
    if (roundComplete) throw StateError('La ronda ya está completa');
    return WoodpeckerPlan(problemCount: problemCount, firstRoundDays: firstRoundDays,
      round: round, completed: completed + 1, roundStart: roundStart);
  }

  /// Starts the next round only after the current round has been completed.
  WoodpeckerPlan startNextRound(DateTime start) {
    if (!roundComplete || planComplete) throw StateError('No hay una siguiente ronda disponible');
    return WoodpeckerPlan(problemCount: problemCount, firstRoundDays: firstRoundDays,
      round: round + 1, completed: 0, roundStart: start);
  }
}
