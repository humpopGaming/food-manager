import 'dart:convert';

/// One line of a recipe's directions: a numbered step, or a heading that groups the steps after it
/// ("For the sauce").
class DirectionStep {
  const DirectionStep(this.text, {this.heading = false});

  final String text;
  final bool heading;
}

const int _maxSteps = 60;
const int _maxStepLength = 2000;

final RegExp _ldJson = RegExp(
  r'''<script\b[^>]*\btype\s*=\s*["']?application/ld\+json["']?[^>]*>(.*?)</script>''',
  caseSensitive: false,
  dotAll: true,
);

/// Reads the directions from a recipe page's schema.org `Recipe` data (JSON-LD), which sites
/// publish for search engines. Returns null when the page has no recipe or no directions.
/// Nothing here is stored: the caller shows the steps and forgets them.
List<DirectionStep>? extractDirections(String html) {
  for (final RegExpMatch match in _ldJson.allMatches(html)) {
    final Object? data;
    try {
      data = jsonDecode(match.group(1)!.trim());
    } on FormatException {
      continue; // a broken block is skipped; another may be fine
    }
    final Map<Object?, Object?>? recipe = _findRecipe(data);
    if (recipe == null) continue;
    final List<DirectionStep> steps = <DirectionStep>[];
    _collect(recipe['recipeInstructions'], steps);
    if (steps.any((DirectionStep s) => !s.heading)) return steps.take(_maxSteps).toList();
  }
  return null;
}

Map<Object?, Object?>? _findRecipe(Object? node) {
  if (node is List) {
    for (final Object? n in node) {
      final Map<Object?, Object?>? found = _findRecipe(n);
      if (found != null) return found;
    }
  } else if (node is Map) {
    if (_isType(node['@type'], 'Recipe')) return node;
    final Map<Object?, Object?>? inGraph = _findRecipe(node['@graph']);
    if (inGraph != null) return inGraph;
  }
  return null;
}

bool _isType(Object? type, String name) => type == name || (type is List && type.contains(name));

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
  String text = _plain(raw);
  if (text.isEmpty) return;
  if (text.length > _maxStepLength) text = text.substring(0, _maxStepLength);
  out.add(DirectionStep(text, heading: heading));
}

/// Strips tags, decodes the common entities and tidies whitespace.
String _plain(String html) {
  String s = html.replaceAll(RegExp(r'<[^>]*>'), ' ');
  s = s.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (Match m) => _codePoint(int.parse(m.group(1)!, radix: 16)));
  s = s.replaceAllMapped(RegExp(r'&#(\d+);'), (Match m) => _codePoint(int.parse(m.group(1)!)));
  const Map<String, String> named = <String, String>{
    '&nbsp;': ' ',
    '&lt;': '<',
    '&gt;': '>',
    '&quot;': '"',
    '&apos;': "'",
    '&ndash;': '–',
    '&mdash;': '—',
    '&deg;': '°',
  };
  named.forEach((String entity, String value) => s = s.replaceAll(entity, value));
  // Last, so that "&amp;lt;" reads as "&lt;" and not "<".
  s = s.replaceAll('&amp;', '&');
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _codePoint(int code) => code > 0 && code <= 0x10FFFF ? String.fromCharCode(code) : '';
