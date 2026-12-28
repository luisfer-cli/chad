/// PGN annotation glyphs (NAGs $1 through $6).
enum MoveGrade {
  good(1, '!', 'Buena'),
  mistake(2, '?', 'Error'),
  brilliant(3, '!!', 'Brillante'),
  blunder(4, '??', 'Error grave'),
  interesting(5, '!?', 'Interesante'),
  inaccuracy(6, '?!', 'Imprecisión');

  const MoveGrade(this.nag, this.glyph, this.label);
  final int nag;
  final String glyph, label;

  static MoveGrade? fromNags(Iterable<int>? nags) {
    if (nags == null) return null;
    for (final nag in nags) {
      if (nag >= 1 && nag <= values.length) return values[nag - 1];
    }
    return null;
  }
}
