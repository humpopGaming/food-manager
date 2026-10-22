import 'recipe_jsonld.dart';

/// One line of a recipe's directions: a numbered step, or a heading that groups the steps after it
/// ("For the sauce").
class DirectionStep {
  const DirectionStep(this.text, {this.heading = false});

  final String text;
  final bool heading;
}

const int _maxSteps = 60;
const int _maxStepLength = 2000;

/// Reads the directions from a recipe page's schema.org `Recipe` data (JSON-LD), which sites
/// publish for search engines. Returns null when the page has no recipe or no directions.
/// Nothing here is stored: the caller shows the steps and forgets them.
List<DirectionStep>? extractDirections(String html) {
  for (final Map<Object?, Object?> recipe in recipeNodes(html)) {
    final List<DirectionStep>? steps = directionStepsOf(recipe);
    if (steps != null) return steps;
  }
  return null;
}

/// The directions of one schema.org `Recipe` object, or null when it has none.
List<DirectionStep>? directionStepsOf(Map<Object?, Object?> recipe) {
  final List<DirectionStep> steps = <DirectionStep>[];
  _collect(recipe['recipeInstructions'], steps);
  return steps.any((DirectionStep s) => !s.heading) ? steps.take(_maxSteps).toList() : null;
}

bool _isType(Object? type, String name) => isJsonLdType(type, name);

void _collect(Object? node, List<DirectionStep> out) {
  if (out.length >= _maxSteps) return;
  if (node is String) {
    // One string may hold the whole method, one step per line.
    for (final String line in node.split(RegExp(r'\r\n|\r|\n|<br\s*/?>', caseSensitive: false))) {
      _add(out, line);
    }
  } else if (node is List) {
    for (final Object? n in node) {
      _collect(n, out);
    }
  } else if (node is Map) {
    if (_isType(node['@type'], 'HowToSection')) {
      final Object? name = node['name'];
      if (name is String) _add(out, name, heading: true);
      _collect(node['itemListElement'], out);
    } else {
      final Object? text = node['text'];
      final Object? name = node['name'];
      if (text is String && text.trim().isNotEmpty) {
        _collect(text, out);
      } else if (name is String) {
        _collect(name, out);
      } else if (node['itemListElement'] != null) {
        _collect(node['itemListElement'], out);
      }
    }
  }
}

void _add(List<DirectionStep> out, String raw, {bool heading = false}) {
  if (out.length >= _maxSteps) return;
  String text = plainText(raw);
  if (text.isEmpty) return;
  if (text.length > _maxStepLength) text = text.substring(0, _maxStepLength);
  out.add(DirectionStep(text, heading: heading));
}
