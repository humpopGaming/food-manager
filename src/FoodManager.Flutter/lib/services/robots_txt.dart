/// A parsed robots.txt, following RFC 9309: groups for the same agent are merged, a group naming
/// our agent overrides the `*` group, the longest matching rule wins (Allow wins a tie), and `*`
/// and a trailing `$` work in paths. Anything we cannot parse is ignored, never fatal.
class RobotsTxt {
  RobotsTxt._(this._groups);

  /// What to use when a site has no robots.txt.
  static final RobotsTxt allowAll = RobotsTxt._(const <String, List<_Rule>>{});

  /// agent token (lower case, or `*`) -> its rules.
  final Map<String, List<_Rule>> _groups;

  factory RobotsTxt.parse(String body) {
    final Map<String, List<_Rule>> groups = <String, List<_Rule>>{};
    List<String> current = <String>[];
    bool lastWasAgent = false;
    for (final String raw in body.split(RegExp(r'\r\n|\r|\n'))) {
      final String line = raw.split('#').first.trim();
      final int colon = line.indexOf(':');
      if (colon <= 0) continue;
      final String key = line.substring(0, colon).trim().toLowerCase();
      final String value = line.substring(colon + 1).trim();
      if (key == 'user-agent') {
        // Consecutive User-agent lines share the rules that follow; a User-agent line after
        // rules starts a new group. Blank lines do not end a group.
        if (!lastWasAgent) current = <String>[];
        current.add(value.toLowerCase());
        for (final String agent in current) {
          groups.putIfAbsent(agent, () => <_Rule>[]);
        }
        lastWasAgent = true;
      } else if (key == 'allow' || key == 'disallow') {
        lastWasAgent = false;
        // An empty Disallow means "nothing is disallowed", so it adds no rule.
        if (value.isEmpty) continue;
        final _Rule rule = _Rule(allow: key == 'allow', pattern: value);
        for (final String agent in current) {
          groups[agent]!.add(rule);
        }
      } else {
        lastWasAgent = false;
      }
    }
    return RobotsTxt._(groups);
  }

  /// Whether [agentToken] (our product name, e.g. `FoodManagerApp`) may fetch [path] (with any
  /// query string, starting with `/`).
  bool allows(String agentToken, String path) {
    final List<_Rule>? rules = _groups[agentToken.toLowerCase()] ?? _groups['*'];
    if (rules == null || rules.isEmpty) return true;
    _Rule? best;
    for (final _Rule rule in rules) {
      if (!rule.matches(path)) continue;
      if (best == null ||
          rule.pattern.length > best.pattern.length ||
          (rule.pattern.length == best.pattern.length && rule.allow)) {
        best = rule;
      }
    }
    return best == null || best.allow;
  }
}

class _Rule {
  _Rule({required this.allow, required this.pattern}) : _regex = _compile(pattern);

  final bool allow;
  final String pattern;
  final RegExp _regex;

  bool matches(String path) => _regex.hasMatch(path);

  static RegExp _compile(String pattern) {
    final bool anchored = pattern.endsWith(r'$');
    final String body = anchored ? pattern.substring(0, pattern.length - 1) : pattern;
    final String escaped = body.split('*').map(RegExp.escape).join('.*');
    return RegExp('^$escaped${anchored ? r'$' : ''}');
  }
}
