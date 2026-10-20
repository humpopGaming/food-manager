import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/services/my_recipes_repository.dart';

import '../test_support.dart';

Recipe _r(String id, [String? title]) => Recipe(
    id: id,
    title: title ?? 'Recipe $id',
    servings: 2,
    ingredients: const <RecipeIngredient>[
      RecipeIngredient(quantity: 1, unit: 'cup', name: 'rice'),
    ],
    sourceName: 'Example',
    sourceUrl: 'https://example.com/$id');

/// Behaviour every implementation shares.
void _sharedBehaviour(String name, Future<MyRecipesRepository> Function() create) {
  group(name, () {
    test('starts with no favourites', () async {
      final MyRecipesRepository repo = await create();
      await repo.load();
      expect(repo.favourites.value, isEmpty);
      expect(repo.isFavourite('a'), isFalse);
    });

    test('favouriting adds the recipe, newest first, and notifies', () async {
      final MyRecipesRepository repo = await create();
      await repo.load();
      int notified = 0;
      repo.favourites.addListener(() => notified++);

      await repo.setFavourite(_r('a'), true);
      await repo.setFavourite(_r('b'), true);

      expect(repo.favourites.value.map((Recipe r) => r.id), <String>['b', 'a']);
      expect(repo.isFavourite('a'), isTrue);
      expect(notified, greaterThanOrEqualTo(2));
    });

    test('favouriting twice does not duplicate, and un-favouriting removes it', () async {
      final MyRecipesRepository repo = await create();
      await repo.load();
      await repo.setFavourite(_r('a'), true);
      await repo.setFavourite(_r('a'), true);
      expect(repo.favourites.value.length, 1);

      await repo.setFavourite(_r('a'), false);
      expect(repo.favourites.value, isEmpty);
      expect(repo.isFavourite('a'), isFalse);
      // Removing something that is not there is harmless.
      await repo.setFavourite(_r('zzz'), false);
    });

    test('own recipes: save adds, saving again edits in place, delete removes', () async {
      final MyRecipesRepository repo = await create();
      await repo.load();
      expect(repo.own.value, isEmpty);

      await repo.saveOwn(_r('a', 'First'));
      await repo.saveOwn(_r('b'));
      expect(repo.own.value.map((Recipe r) => r.id), <String>['b', 'a']);
      expect(repo.isOwn('a'), isTrue);

      await repo.saveOwn(_r('a', 'Edited'));
      expect(repo.own.value.map((Recipe r) => r.title), <String>['Recipe b', 'Edited']);

      await repo.deleteOwn('a');
      expect(repo.own.value.map((Recipe r) => r.id), <String>['b']);
      expect(repo.isOwn('a'), isFalse);
      await repo.deleteOwn('nope');
    });

    test('editing an own recipe updates its favourite copy; deleting removes it', () async {
      final MyRecipesRepository repo = await create();
      await repo.load();
      await repo.saveOwn(_r('a', 'First'));
      await repo.setFavourite(_r('a', 'First'), true);

      await repo.saveOwn(_r('a', 'Edited'));
      expect(repo.favourites.value.single.title, 'Edited');

      await repo.deleteOwn('a');
      expect(repo.favourites.value, isEmpty);
    });

    test('hasAny is true with an own recipe or a favourite', () async {
      final MyRecipesRepository repo = await create();
      await repo.load();
      expect(repo.hasAny, isFalse);
      await repo.saveOwn(_r('a'));
      expect(repo.hasAny, isTrue);
      await repo.deleteOwn('a');
      await repo.setFavourite(_r('b'), true);
      expect(repo.hasAny, isTrue);
    });
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  _sharedBehaviour('InMemoryMyRecipesRepository', () async => InMemoryMyRecipesRepository());

  group('InMemoryMyRecipesRepository failures', () {
    test('a failed save leaves the favourites unchanged and throws', () async {
      final InMemoryMyRecipesRepository repo = InMemoryMyRecipesRepository();
      await repo.load();
      await repo.setFavourite(_r('a'), true);
      repo.failWrites = true;
      await expectLater(repo.setFavourite(_r('b'), true), throwsA(isA<FileSystemException>()));
      expect(repo.favourites.value.map((Recipe r) => r.id), <String>['a']);
    });

    test('a failed save of an own recipe leaves them unchanged and throws', () async {
      final InMemoryMyRecipesRepository repo = InMemoryMyRecipesRepository();
      await repo.load();
      repo.failWrites = true;
      await expectLater(repo.saveOwn(_r('a')), throwsA(isA<FileSystemException>()));
      expect(repo.own.value, isEmpty);
    });
  });

  group('JsonMyRecipesRepository', () {
    late Directory dir;
    setUp(() async => dir = await createTempDocumentsDir());

    File file() => File('${dir.path}${Platform.pathSeparator}my_recipes.json');

    _sharedBehaviour('shared behaviour', () async => JsonMyRecipesRepository());

    test('favourites survive a restart, with the whole recipe', () async {
      final JsonMyRecipesRepository first = JsonMyRecipesRepository();
      await first.load();
      await first.setFavourite(_r('a', 'Lentil dal'), true);

      final JsonMyRecipesRepository second = JsonMyRecipesRepository();
      await second.load();
      expect(second.isFavourite('a'), isTrue);
      final Recipe back = second.favourites.value.single;
      expect(back.title, 'Lentil dal');
      expect(back.ingredients.single.name, 'rice');
      expect(back.sourceUrl, 'https://example.com/a');
    });

    test('own recipes survive a restart, with method and notes', () async {
      final JsonMyRecipesRepository first = JsonMyRecipesRepository();
      await first.load();
      await first.saveOwn(Recipe(
        id: 'mine',
        title: 'Gran stew',
        servings: 4,
        ingredients: const <RecipeIngredient>[RecipeIngredient(quantity: 2, unit: 'kg', name: 'beef')],
        method: 'Brown it. Simmer.',
        notes: 'Better next day',
        tags: const <String>['comfort'],
      ));

      final JsonMyRecipesRepository second = JsonMyRecipesRepository();
      await second.load();
      expect(second.isOwn('mine'), isTrue);
      final Recipe back = second.own.value.single;
      expect(back.method, 'Brown it. Simmer.');
      expect(back.notes, 'Better next day');
      expect(back.tags, <String>['comfort']);
      expect(back.ingredients.single.unit, 'kg');
    });

    test('saving a favourite does not lose own recipes (and the reverse)', () async {
      final JsonMyRecipesRepository repo = JsonMyRecipesRepository();
      await repo.load();
      await repo.saveOwn(_r('mine'));
      await repo.setFavourite(_r('fav'), true);
      final JsonMyRecipesRepository again = JsonMyRecipesRepository();
      await again.load();
      expect(again.own.value.map((Recipe r) => r.id), <String>['mine']);
      expect(again.favourites.value.map((Recipe r) => r.id), <String>['fav']);
    });

    test('an unreadable file means no favourites, is reported, and saving works again', () async {
      final JsonMyRecipesRepository seeded = JsonMyRecipesRepository();
      await seeded.load();
      await seeded.setFavourite(_r('a'), true);
      file().writeAsStringSync('{{{ not json');

      final List<String> contexts = <String>[];
      final JsonMyRecipesRepository repo =
          JsonMyRecipesRepository(onError: (Object e, StackTrace? s, String c) => contexts.add(c));
      await repo.load();
      expect(repo.favourites.value, isEmpty);
      expect(contexts, <String>['my_recipes.load']);

      await repo.setFavourite(_r('b'), true);
      final JsonMyRecipesRepository again = JsonMyRecipesRepository();
      await again.load();
      expect(again.favourites.value.map((Recipe r) => r.id), <String>['b']);
    });

    test('one malformed entry is skipped, the rest still load', () async {
      final JsonMyRecipesRepository seeded = JsonMyRecipesRepository();
      await seeded.load(); // creates the file from the seed
      file().writeAsStringSync(
        '{"favourites":[{"id":"ok","title":"Fine","servings":2,"ingredients":[]},5,{"title":"no id"}]}',
      );

      final JsonMyRecipesRepository repo = JsonMyRecipesRepository();
      await repo.load();
      expect(repo.favourites.value.map((Recipe r) => r.id), <String>['ok']);
    });
  });
}
