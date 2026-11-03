import 'dart:convert';

final RegExp _ldJson = RegExp(
  r'''<script\b[^>]*\btype\s*=\s*["']?application/ld\+json["']?[^>]*>(.*?)</script>''',
  caseSensitive: false,
  dotAll: true,
);

/// The schema.org `Recipe` object of each JSON-LD block in a page (sites publish these for search
/// engines), one per block that has one, in page order. A block that is not valid JSON is skipped;
/// another may be fine. The Recipe may be the block itself, inside a list, or inside an `@graph`.
Iterable<Map<Object?, Object?>> recipeNodes(String html) sync* {
  for (final RegExpMatch match in _ldJson.allMatches(html)) {
    final Object? data;
    try {
      data = jsonDecode(match.group(1)!.trim());
    } on FormatException {
      continue;
    }
    final Map<Object?, Object?>? recipe = _findRecipe(data);
    if (recipe != null) yield recipe;
  }
}

Map<Object?, Object?>? _findRecipe(Object? node) {
  if (node is List) {
    for (final Object? n in node) {
      final Map<Object?, Object?>? found = _findRecipe(n);
      if (found != null) return found;
    }
  } else if (node is Map) {
    if (isJsonLdType(node['@type'], 'Recipe')) return node;
    final Map<Object?, Object?>? inGraph = _findRecipe(node['@graph']);
    if (inGraph != null) return inGraph;
  }
  return null;
}

/// The object with this `@id` anywhere in the page's JSON-LD (sites often give the recipe's picture
/// as a reference like `{"@id": "#primaryimage"}` to an `ImageObject` elsewhere in the `@graph`).
Map<Object?, Object?>? jsonLdNodeById(String html, String id) {
  Map<Object?, Object?>? search(Object? node) {
    if (node is List) {
      for (final Object? n in node) {
        final Map<Object?, Object?>? found = search(n);
        if (found != null) return found;
      }
    } else if (node is Map) {
      // A bare reference ({"@id": ...} alone) is not the object itself.
      if (node['@id'] == id && node.length > 1) return node;
      return search(node['@graph']);
    }
    return null;
  }

  for (final RegExpMatch match in _ldJson.allMatches(html)) {
    final Object? data;
    try {
      data = jsonDecode(match.group(1)!.trim());
    } on FormatException {
      continue;
    }
    final Map<Object?, Object?>? found = search(data);
    if (found != null) return found;
  }
  return null;
}

bool isJsonLdType(Object? type, String name) => type == name || (type is List && type.contains(name));

/// Strips tags, decodes the common entities and tidies whitespace.
String plainText(String html) {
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
