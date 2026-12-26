import 'package:chad/models/woodpecker_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('calcula rondas reducidas hasta un día', () {
    expect(WoodpeckerPlan.roundDurations(30), [30, 15, 8, 4, 2, 1]);
    expect(WoodpeckerPlan.roundDurations(1), [1]);
    expect(() => WoodpeckerPlan.roundDurations(0), throwsArgumentError);
  });

  test('proyecta objetivos diarios, retrasos y cambio de ronda', () {
    final start = DateTime(2026, 3, 1, 23, 55);
    var plan = WoodpeckerPlan(problemCount: 5, firstRoundDays: 3,
      round: 0, completed: 0, roundStart: start);
    expect(plan.dailyTarget(start), 2);
    expect(plan.dueToday(start), 2);
    plan = plan.recordCompletion().recordCompletion();
    expect(plan.dueToday(start), 0);
    expect(plan.dailyTarget(DateTime(2026, 3, 2)), 2);
    expect(plan.dueToday(DateTime(2026, 3, 2)), 2);
    expect(plan.daysRemaining(DateTime(2026, 3, 3, 23, 59)), 1);
    expect(plan.isOverdue(DateTime(2026, 3, 4)), isTrue);
    expect(plan.dailyTarget(DateTime(2026, 3, 4)), 3);
    plan = plan.recordCompletion().recordCompletion().recordCompletion();
    expect(plan.roundComplete, isTrue);
    expect(plan.isOverdue(DateTime(2026, 3, 4)), isFalse);
    final next = plan.startNextRound(DateTime(2026, 3, 5));
    expect(next.duration, 2);
    expect(next.completed, 0);
    expect(() => next.startNextRound(DateTime(2026, 3, 5)), throwsStateError);
  });
}
