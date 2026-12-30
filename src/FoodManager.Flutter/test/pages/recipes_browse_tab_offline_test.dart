import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe_filters.dart';
import 'package:food_manager/pages/recipes_browse_tab.dart';
import 'package:food_manager/services/directions_fetcher.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/recipe_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailingSource extends FakeRecipeSource {
  _FailingSource(this.error);
  final Object error;

  @override
  Future<RecipePage> search({
    String query = '',
    RecipeFilters filters = const RecipeFilters(),
    int page = 0,
    int pageSize = 10,
  }) async =>
      throw error;
}

void main() {
  Future<List<String>> reportedAfterSearchFailsWith(WidgetTester tester, Object error) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final List<String> reported = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RecipesBrowseTab(
          source: _FailingSource(error),
          settings: SettingsService(),
          openUrl: (_) async => true,
          myRecipes: InMemoryMyRecipesRepository(),
          directions: FakeDirectionsFetcher(),
          onError: (Object e, StackTrace? s, String area) => reported.add(area),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return reported;
  }

  for (final Object error in <Object>[
    const HttpException('Connection closed while receiving data'),
    const HandshakeException('dropped'),
  ]) {
    testWidgets('a connection dropped during a search (${error.runtimeType}) is not reported (#149)', (tester) async {
      expect(await reportedAfterSearchFailsWith(tester, error), isEmpty);
    });
  }

  testWidgets('an unexpected search failure is reported', (tester) async {
    expect(await reportedAfterSearchFailsWith(tester, StateError('bug')), <String>['recipes.search']);
  });
}
