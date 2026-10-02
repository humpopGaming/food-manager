import 'package:ff/changes.dart';
import 'package:ff/config.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

FactoryConfig get config => FactoryConfig.parse(fullConfigYaml).config!;

void main() {
  test('app-only change: no backend, no infra, only commands without when_changed', () {
    final c = computeChanges(config, ['src/FoodManager.Flutter/lib/pages/settings_page.dart']);
    expect(c.backendChanged, isFalse);
    expect(c.infraChanged, isFalse);
    expect(c.unitCommands.map((u) => u.run), ['flutter test']);
    expect(c.affectedAreas, isEmpty);
  });

  test('backend change turns on the backend flag and its when_changed commands', () {
    final c = computeChanges(config, ['src/FoodManager.Api/Controllers/X.cs']);
    expect(c.backendChanged, isTrue);
    expect(c.infraChanged, isFalse);
    expect(c.unitCommands.map((u) => u.run), ['flutter test', 'dotnet test FoodManager.slnx']);
  });

  test('infra change is both backend and infra', () {
    final c = computeChanges(config, ['infra/lambda.tf']);
    expect(c.backendChanged, isTrue);
    expect(c.infraChanged, isTrue);
  });

  test('affected areas match required_when_changed relative to the repo or to flutter_dir', () {
    final c = computeChanges(config, ['src/FoodManager.Flutter/lib/services/ai_categorization_service.dart']);
    expect(c.affectedAreas, ['lib/services/ai_categorization_service.dart']);
  });

  test('a directory entry (trailing /) matches everything under it', () {
    expect(pathMatches('src/FoodManager.Api/', 'src/FoodManager.Api/a/b.cs'), isTrue);
    expect(pathMatches('src/FoodManager.Api/', 'src/FoodManager.ApiTools/x'), isFalse);
    expect(pathMatches('lib/a.dart', 'lib/a.dart'), isTrue);
  });

  group('docs-only merges (the dev workflow paths-ignore)', () {
    const ignored = ['**.md', 'specs/**', 'docs/**'];
    test('only markdown, specs and docs → docs-only', () {
      expect(docsOnly(['README.md', 'specs/021-x/plan.md', 'docs/a/b.png', 'src/x/NOTES.md'], ignored), isTrue);
    });
    test('any other file → not docs-only', () {
      expect(docsOnly(['README.md', 'src/x.dart'], ignored), isFalse);
      expect(docsOnly(['specsheet.txt'], ignored), isFalse);
    });
    test('an empty change is not docs-only (nothing to decide)', () {
      expect(docsOnly([], ignored), isFalse);
    });
  });
}
