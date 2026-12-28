import 'package:flutter/material.dart';

import '../../models/move_grade.dart';
import '../../theme/move_grade_colors.dart';

class MarkedMoveText extends StatelessWidget {
  const MarkedMoveText(this.text, {required this.grade, this.style, this.semanticsLabel, super.key});

  final String text;
  final MoveGrade? grade;
  final TextStyle? style;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final grade = this.grade;
    if (grade == null) return Text(text, style: style, semanticsLabel: semanticsLabel);
    return Material(
      shape: const StadiumBorder(),
      color: MoveGradeColors.fill(grade),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        child: Text(text, semanticsLabel: semanticsLabel,
          style: (style ?? Theme.of(context).textTheme.labelLarge)?.copyWith(color: MoveGradeColors.onGrade)),
      ),
    );
  }
}
