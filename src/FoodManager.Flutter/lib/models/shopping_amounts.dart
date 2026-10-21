/// Adding up amounts for the shopping list (#75): three recipes that each need 1 kg of chicken become one
/// "3 kg". Amounts only add when they are the same kind of thing: grams with kilograms, millilitres with
/// litres, teaspoons with tablespoons, counts with counts. Anything else ("2 cloves" and "1 tbsp") stays
/// as separate parts rather than guessing a conversion.
library;

/// One amount as it goes on a list Item: a quantity and an optional unit.
class ListAmount {
  const ListAmount(this.quantity, [this.unit]);

  final double quantity;
  final String? unit;

  /// "1.6 kg", "3", "2 cloves".
  String get label => '${_trim(quantity)}${unit == null ? '' : ' $unit'}';

  @override
  bool operator ==(Object other) => other is ListAmount && other.quantity == quantity && other.unit == unit;

  @override
  int get hashCode => Object.hash(quantity, unit);

  @override
  String toString() => 'ListAmount($label)';
}

String _trim(double v) {
  final String s = v.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// What kind of thing a unit measures, and how many base units one of it is.
class _Kind {
  const _Kind(this.family, this.factor, {this.word});

  /// Units in the same family add together.
  final String family;
  final double factor;

  /// For "other" units (clove, tin, bunch): the singular word, so "cloves" and "clove" add.
  final String? word;
}

const Map<String, _Kind> _kinds = <String, _Kind>{
  'g': _Kind('mass', 1),
  'gram': _Kind('mass', 1),
  'grams': _Kind('mass', 1),
  'kg': _Kind('mass', 1000),
  'kilo': _Kind('mass', 1000),
  'kilos': _Kind('mass', 1000),
  'kilogram': _Kind('mass', 1000),
  'kilograms': _Kind('mass', 1000),
  'ml': _Kind('vol', 1),
  'millilitre': _Kind('vol', 1),
  'millilitres': _Kind('vol', 1),
  'milliliter': _Kind('vol', 1),
  'milliliters': _Kind('vol', 1),
  'cl': _Kind('vol', 10),
  'dl': _Kind('vol', 100),
  'l': _Kind('vol', 1000),
  'litre': _Kind('vol', 1000),
  'litres': _Kind('vol', 1000),
  'liter': _Kind('vol', 1000),
  'liters': _Kind('vol', 1000),
  'oz': _Kind('oz', 1),
  'ounce': _Kind('oz', 1),
  'ounces': _Kind('oz', 1),
  'lb': _Kind('oz', 16),
  'lbs': _Kind('oz', 16),
  'pound': _Kind('oz', 16),
  'pounds': _Kind('oz', 16),
  'tsp': _Kind('spoon', 1),
  'teaspoon': _Kind('spoon', 1),
  'teaspoons': _Kind('spoon', 1),
  'tbsp': _Kind('spoon', 3),
  'tablespoon': _Kind('spoon', 3),
  'tablespoons': _Kind('spoon', 3),
  'cup': _Kind('cup', 1),
  'cups': _Kind('cup', 1),
};

_Kind _kindOf(String? unit) {
  final String u = (unit ?? '').trim().toLowerCase().replaceAll('.', '');
  if (u.isEmpty) return const _Kind('count', 1);
  final _Kind? known = _kinds[u];
  if (known != null) return known;
  // Any other word: clove/cloves, tin/tins, bunch/bunches, pinch/pinches. Same word adds.
  final String singular = u.endsWith('ches') || u.endsWith('shes') || u.endsWith('xes')
      ? u.substring(0, u.length - 2)
      : (u.endsWith('s') && u.length > 2 ? u.substring(0, u.length - 1) : u);
  return _Kind('word:$singular', 1, word: singular);
}

String _plural(String word, double quantity) {
  if (quantity == 1) return word;
  if (word.endsWith('ch') || word.endsWith('sh') || word.endsWith('s') || word.endsWith('x')) return '${word}es';
  return '${word}s';
}

double _round(double v, int places) {
  final double f = [1.0, 10.0, 100.0, 1000.0][places];
  return (v * f).round() / f;
}

/// A total in [family]'s base unit, turned into the unit a person would say.
ListAmount _format(String family, double base, String? word) {
  switch (family) {
    case 'mass':
      return base >= 1000 ? ListAmount(_round(base / 1000, 2), 'kg') : ListAmount(_roundSmall(base), 'g');
    case 'vol':
      return base >= 1000 ? ListAmount(_round(base / 1000, 2), 'l') : ListAmount(_roundSmall(base), 'ml');
    case 'oz':
      return base >= 16 ? ListAmount(_round(base / 16, 2), 'lb') : ListAmount(_round(base, 2), 'oz');
    case 'spoon':
      final double tbsp = base / 3;
      return base >= 3 && (tbsp - tbsp.roundToDouble()).abs() < 0.001
          ? ListAmount(tbsp.roundToDouble(), 'tbsp')
          : ListAmount(_round(base, 2), 'tsp');
    case 'cup':
      return ListAmount(_round(base, 2), base == 1 ? 'cup' : 'cups');
    case 'count':
      // You cannot buy half a lemon.
      return ListAmount(base.ceilToDouble());
    default:
      final double whole = base.ceilToDouble();
      return ListAmount(whole, _plural(word ?? 'item', whole));
  }
}

/// Grams and millilitres are rounded the way a recipe writes them: to 5 from 100, otherwise to 1.
double _roundSmall(double v) => v >= 100
    ? (v / 5).round() * 5.0
    : _round(v, 0) == 0
        ? _round(v, 1)
        : _round(v, 0);

/// Collects the amounts one ingredient is needed in across several recipes.
class AmountAccumulator {
  final Map<String, double> _bases = <String, double>{};
  final Map<String, String?> _words = <String, String?>{};

  /// True once at least one amount (not just a name) has been added.
  bool get hasAmount => _bases.isNotEmpty;

  /// Adds [quantity] [unit]. A line with no quantity ("salt", "a pinch") says only that the ingredient is
  /// needed, so it adds nothing.
  void add(double? quantity, String? unit) {
    if (quantity == null || quantity <= 0) return;
    final _Kind kind = _kindOf(unit);
    _bases[kind.family] = (_bases[kind.family] ?? 0) + quantity * kind.factor;
    _words[kind.family] = kind.word;
  }

  /// One amount per kind, in the order first met. Empty when only names were added.
  List<ListAmount> get parts => <ListAmount>[
        for (final MapEntry<String, double> e in _bases.entries) _format(e.key, e.value, _words[e.key]),
      ];
}

/// "1.6 kg", or "2 cloves + 1 tbsp" when the kinds differ.
String describeAmounts(List<ListAmount> parts) => parts.map((ListAmount a) => a.label).join(' + ');

/// [existing] (an Item's quantity and unit; a missing quantity counts as 1) plus [extra], or null when they
/// are not the same kind of thing and cannot be added.
ListAmount? mergeAmount(double? existingQuantity, String? existingUnit, ListAmount extra) {
  final _Kind have = _kindOf(existingUnit);
  final _Kind add = _kindOf(extra.unit);
  if (have.family != add.family) return null;
  final double base = (existingQuantity ?? 1) * have.factor + extra.quantity * add.factor;
  return _format(have.family, base, add.word ?? have.word);
}
