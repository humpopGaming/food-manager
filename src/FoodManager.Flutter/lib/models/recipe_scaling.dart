/// Shows a scaled ingredient amount the way a cook would write it: kitchen fractions for small
/// amounts ("⅓ cup", never "0.333"), whole numbers for larger ones, and steps of 5 from 100 up
/// (so "337.5 g" reads "340 g").
String formatQuantity(double value) {
  if (value >= 100) return '${(value / 5).round() * 5}';
  if (value >= 10) return '${value.round()}';

  // Nearest kitchen fraction, counting the next whole number as a candidate (9.96 -> 10).
  const List<(double, String)> fractions = <(double, String)>[
    (0, ''),
    (0.125, '⅛'),
    (0.25, '¼'),
    (1 / 3, '⅓'),
    (0.5, '½'),
    (2 / 3, '⅔'),
    (0.75, '¾'),
    (0.875, '⅞'),
    (1, ''),
  ];
  int whole = value.floor();
  final double rest = value - whole;
  (double, String) best = fractions.first;
  for (final (double, String) f in fractions) {
    if ((f.$1 - rest).abs() < (best.$1 - rest).abs()) best = f;
  }
  if (best.$1 == 1) {
    whole += 1;
    best = fractions.first;
  }
  // A tiny but real amount never rounds away to nothing.
  if (whole == 0 && best.$2.isEmpty) return '⅛';
  return '${whole == 0 ? '' : whole}${best.$2}';
}
