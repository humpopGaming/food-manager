import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/robots_txt.dart';

void main() {
  const String agent = 'FoodManagerApp';

  test('an empty or missing file allows everything', () {
    expect(RobotsTxt.parse('').allows(agent, '/recipes/x'), isTrue);
    expect(RobotsTxt.allowAll.allows(agent, '/anything'), isTrue);
  });

  test('Disallow blocks a path prefix; an empty Disallow blocks nothing', () {
    final RobotsTxt r = RobotsTxt.parse('User-agent: *\nDisallow: /private/\n');
    expect(r.allows(agent, '/private/page'), isFalse);
    expect(r.allows(agent, '/recipes/page'), isTrue);
    expect(RobotsTxt.parse('User-agent: *\nDisallow:\n').allows(agent, '/x'), isTrue);
  });

  test('Disallow: / blocks the whole site', () {
    expect(RobotsTxt.parse('User-agent: *\nDisallow: /').allows(agent, '/recipes/x'), isFalse);
  });

  test('the longest matching rule wins, and Allow wins a tie', () {
    final RobotsTxt r = RobotsTxt.parse('User-agent: *\nDisallow: /recipes/\nAllow: /recipes/public/\n');
    expect(r.allows(agent, '/recipes/secret'), isFalse);
    expect(r.allows(agent, '/recipes/public/a'), isTrue);
    expect(RobotsTxt.parse('User-agent: *\nDisallow: /a\nAllow: /a\n').allows(agent, '/a'), isTrue);
  });

  test('wildcards and end anchors', () {
    final RobotsTxt r = RobotsTxt.parse('User-agent: *\nDisallow: /*.pdf\$\nDisallow: /search*\n');
    expect(r.allows(agent, '/docs/menu.pdf'), isFalse);
    expect(r.allows(agent, '/docs/menu.pdf.html'), isTrue);
    expect(r.allows(agent, '/search?q=x'), isFalse);
    expect(r.allows(agent, '/recipes/search-tips'), isTrue);
  });

  test('comments, blank lines, case and stray whitespace are tolerated', () {
    final RobotsTxt r = RobotsTxt.parse('# hello\n\nUSER-AGENT:   *   # everyone\r\ndisallow: /x # nope\r\n');
    expect(r.allows(agent, '/x/y'), isFalse);
    expect(r.allows(agent, '/y'), isTrue);
  });

  test('groups for the same agent are merged, even when separated by blank lines', () {
    final RobotsTxt r = RobotsTxt.parse(
      'User-agent: *\nDisallow: /wp-admin/\n\nUser-agent: *\nSitemap: https://x/s.xml\nDisallow: /members/\n',
    );
    expect(r.allows(agent, '/wp-admin/a'), isFalse);
    expect(r.allows(agent, '/members/a'), isFalse);
    expect(r.allows(agent, '/recipes/a'), isTrue);
  });

  test('a group naming this agent overrides the * group', () {
    final RobotsTxt r = RobotsTxt.parse(
      'User-agent: *\nDisallow: /\n\nUser-agent: FoodManagerApp\nDisallow: /private/\n',
    );
    expect(r.allows(agent, '/recipes/a'), isTrue);
    expect(r.allows(agent, '/private/a'), isFalse);
    expect(r.allows('SomeoneElse', '/recipes/a'), isFalse);
  });

  test('several User-agent lines share the rules that follow them', () {
    final RobotsTxt r = RobotsTxt.parse('User-agent: BotA\nUser-agent: FoodManagerApp\nDisallow: /x\n');
    expect(r.allows(agent, '/x'), isFalse);
  });

  test('agent matching is case-insensitive and uses the product token, not the full UA string', () {
    final RobotsTxt r = RobotsTxt.parse('User-agent: foodmanagerapp\nDisallow: /x\n');
    expect(r.allows('FoodManagerApp', '/x'), isFalse);
  });

  test('a path with a query string is matched including the query', () {
    final RobotsTxt r = RobotsTxt.parse('User-agent: *\nDisallow: /*?print=1\n');
    expect(r.allows(agent, '/recipes/a?print=1'), isFalse);
    expect(r.allows(agent, '/recipes/a'), isTrue);
  });
}
