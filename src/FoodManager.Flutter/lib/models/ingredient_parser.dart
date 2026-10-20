import 'recipe.dart';

/// Turns pasted ingredient text into quantity / unit / name rows (#76, P4b). Pure and forgiving: a
/// line it cannot read as an amount is kept whole as a name, so nothing the user pasted is lost.

const Map<String, String> _unicodeFractions = <String, String>{
  '¼': '0.25', '½': '0.5', '¾': '0.75', '⅓': '0.3333333', '⅔': '0.6666667', //
  '⅛': '0.125', '⅜': '0.375', '⅝': '0.625', '⅞': '0.875',
};

const Set<String> _units = <String>{
  'g', 'kg', 'mg', 'ml', 'l', 'cl', 'dl', 'litre', 'litres', 'liter', 'liters', 'oz', 'lb', 'lbs', //
  'tsp', 'tbsp', 'cup', 'cups', 'pinch', 'pinches', 'dash', 'clove', 'cloves', 'tin', 'tins', 'can', //
  'cans', 'bunch', 'bunches', 'slice', 'slices', 'pack', 'packs', 'packet', 'packets', 'handful', //
  'handfuls', 'sprig', 'sprigs', 'stick', 'sticks', 'piece', 'pieces', 'head', 'heads', 'thumb',
};

final RegExp _glyphAmount = RegExp(r'^(\d+)?\s*([' + _unicodeFractions.keys.join() + r'])');
final RegExp _bullet = RegExp(r'^\s*(?:[-*•·–]+|\d+[.)])\s+');
final RegExp _number = RegExp(r'^(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?|\.\d+)');

/// Reads one line, or null when it holds nothing (blank, or only a bullet).
RecipeIngredient? parseIngredientLine(String line) {
  String text = line.trim();
  text = text.replaceFirst(_bullet, '');
  if (RegExp(r'^[-*•·–]+$').hasMatch(text)) return null;
  text = text.trim();
  if (text.isEmpty) return null;

  // "1½" -> "1.5"; a lone "½" -> "0.5". A whole number followed by a fraction becomes a sum.
  text = text.replaceFirstMapped(_glyphAmount, (Match m) {
    final double whole = double.tryParse(m.group(1) ?? '0') ?? 0;
    return '${whole + double.parse(_unicodeFractions[m.group(2)]!)} ';
  });
  text = text.trim();

  double? quantity;
  final Match? n = _number.firstMatch(text);
  if (n != null) {
    quantity = _toNumber(n.group(0)!);
    text = text.substring(n.end);
    // "2-3 cloves" is a range: keep the first number, drop the rest.
    text = text.replaceFirst(RegExp(r'^\s*[-–]\s*\d+(?:\.\d+)?'), '');
  }
  text = text.trim();

  String? unit;
  final Match? w = RegExp(r'^([A-Za-z]+)\.?(?=\s|$)').firstMatch(text);
  if (w != null && _units.contains(w.group(1)!.toLowerCase())) {
    unit = w.group(1)!;
    text = text.substring(w.end).trim();
    text = text.replaceFirst(RegExp(r'^of\s+', caseSensitive: false), '');
  }

  if (text.isEmpty) {
    // "2" or "3 cups" alone: nothing to name, so keep what was pasted.
    return RecipeIngredient(name: line.trim().replaceFirst(_bullet, ''));
  }
  return RecipeIngredient(quantity: quantity, unit: unit, name: text);
}

double _toNumber(String s) {
  final List<String> parts = s.trim().split(RegExp(r'\s+'));
  double total = 0;
  for (final String part in parts) {
    if (part.contains('/')) {
      final List<String> f = part.split('/');
      final double d = double.parse(f[1]);
      total += d == 0 ? 0 : double.parse(f[0]) / d;
    } else {
      total += double.parse(part);
    }
  }
  return total;
}

/// The number in an amount box ("2", "1/2", "1 1/2", "½", "1½", "2.5"), or null when it is not one.
double? parseQuantityText(String text) {
  final String t = text.trim();
  if (t.isEmpty) return null;
  final RecipeIngredient? parsed = parseIngredientLine('$t x');
  return parsed != null && parsed.quantity != null && parsed.name == 'x' && parsed.unit == null
      ? parsed.quantity
      : null;
}

/// One row per non-blank line of [text].
List<RecipeIngredient> splitPastedIngredients(String text) =>
    text.split(RegExp(r'\r?\n')).map(parseIngredientLine).whereType<RecipeIngredient>().toList();
