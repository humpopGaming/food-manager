/// Shows a scaled ingredient amount the way a cook would write it: kitchen fractions for small
/// amounts ("⅓ cup", never "0.333"), whole numbers for larger ones, and steps of 5 from 100 up
/// (so "337.5 g" reads "340 g"). Metric units never use fractions; see [formatAmount].
String formatQuantity(double value) {
  if (value >= 100) return '${(value / 5).round() * 5}';
  if (value >= 10) return '${value.round()}';

  // Nearest kitchen fraction, counting the next whole number as a candidate (9.96 -> 10). Eighths
  // and thirds together keep the shown amount within about a tenth of the true one.
  const List<(double, String)> fractions = <(double, String)>[
    (0, ''),
    (0.125, '⅛'),
    (0.25, '¼'),
    (1 / 3, '⅓'),
    (0.375, '⅜'),
    (0.5, '½'),
    (0.625, '⅝'),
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

const Map<String, String> _pluralToSingular = <String, String>{
  'cups': 'cup',
  'tins': 'tin',
  'cans': 'can',
  'cloves': 'clove',
  'bunches': 'bunch',
  'handfuls': 'handful',
  'pinches': 'pinch',
  'slices': 'slice',
  'packs': 'pack',
  'packets': 'packet',
  'litres': 'litre',
  'liters': 'liter',
  'sprigs': 'sprig',
  'sticks': 'stick',
  'pieces': 'piece',
  'heads': 'head',
};

const Set<String> _wordUnits = <String>{
  'cup', 'tin', 'can', 'clove', 'bunch', 'handful', 'pinch', 'slice', 'pack', 'packet', 'litre', 'liter', //
  'sprig', 'stick', 'piece', 'head', 'thumb',
};

String _pluralOf(String singular) => switch (singular) {
      'bunch' => 'bunches',
      'pinch' => 'pinches',
      'handful' => 'handfuls',
      _ => '${singular}s',
    };

/// The amount of one ingredient line after scaling, as `(number, unit)` ready to show. Grams and
/// millilitres switch to kg and l at 1000 (and back below 1), never use fractions, and keep a
/// sensible precision; word units ("cup", "tin", "bunch") take the plural once more than one is
/// shown, so a scaled "1 cup" never reads "2 cup". Abbreviations (tsp, tbsp) are left alone.
({String number, String unit}) formatAmount(double quantity, String? unit) {
  final String raw = (unit ?? '').trim();
  final String lower = raw.toLowerCase();
  switch (lower) {
    case 'g' || 'gram' || 'grams':
      return _metric(quantity, small: 'g', big: 'kg', perBig: 1000);
    case 'kg' || 'kilogram' || 'kilograms':
      return _metric(quantity * 1000, small: 'g', big: 'kg', perBig: 1000);
    case 'ml' || 'millilitre' || 'millilitres':
      return _metric(quantity, small: 'ml', big: 'l', perBig: 1000);
    case 'l':
      return _metric(quantity * 1000, small: 'ml', big: 'l', perBig: 1000);
    case 'litre' || 'litres' || 'liter' || 'liters':
      // Spelled out in the recipe, so it stays a word and takes the plural.
      final bool us = lower.startsWith('liter');
      return _metric(quantity * 1000, small: 'ml', big: us ? 'liter' : 'litre', perBig: 1000, pluralBig: true);
  }

  final String number = formatQuantity(quantity);
  final String singular = _pluralToSingular[lower] ?? lower;
  if (_wordUnits.contains(singular)) {
    // More than one shown means a whole number above 1 or a mixed number such as 1½.
    final bool plural = quantity >= 1.5 || (quantity >= 1 && number != '1');
    return (number: number, unit: plural ? _pluralOf(singular) : singular);
  }
  return (number: number, unit: raw);
}

({String number, String unit}) _metric(
  double smallAmount, {
  required String small,
  required String big,
  required int perBig,
  bool pluralBig = false,
}) {
  if (smallAmount >= perBig) {
    final double v = smallAmount / perBig;
    // Two decimals at most, trailing zeros dropped: 1.5, 1.25, 12.
    final String n =
        v >= 10 ? '${v.round()}' : ((v * 20).round() / 20).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return (number: n, unit: pluralBig && n != '1' ? '${big}s' : big);
  }
  if (smallAmount >= 100) return (number: '${(smallAmount / 5).round() * 5}', unit: small);
  if (smallAmount >= 10) return (number: '${smallAmount.round()}', unit: small);
  final String n = ((smallAmount * 10).round() / 10).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
  return (number: n == '0' ? '0.1' : n, unit: small);
}

/// True when the batch at least doubles or at most halves. Salt, spices and raising agents do not
/// scale in a straight line then, and cooking times and pan size change, so the page says so.
bool scaleNeedsTasteNote({required int fromServings, required int toServings}) {
  final double ratio = toServings / fromServings;
  return ratio >= 2 || ratio <= 0.5;
}
