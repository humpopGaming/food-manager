import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/recipe.dart';
import 'package:food_manager/models/signed_in_account.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/auth_api.dart';
import 'package:food_manager/services/auth_service.dart';
import 'package:food_manager/services/fake_recipe_source.dart';
import 'package:food_manager/services/http_my_recipes_repository.dart';
import 'package:food_manager/services/http_recipe_source.dart';
import 'package:food_manager/services/my_recipes_repository.dart';
import 'package:food_manager/services/recipe_importer.dart';
import 'package:food_manager/services/recipe_to_list_service.dart';
import 'package:food_manager/services/session_token_store.dart';

import '../test_support.dart';

class _MemSecure implements SecureKeyValueStore {
  final Map<String, String> values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _SignInApi extends AuthApi {
  _SignInApi() : super(baseUrl: 'http://127.0.0.1:1');

  @override
  Future<SignInResult> emailVerify({required String email, required String code, required String deviceId}) async =>
      const SignInResult(
          sessionToken: 'tok', account: SignedInAccount(email: 'a@example.com', methods: <SignInMethodInfo>[]));
}

/// Records what the account change did to the device's copy of the recipes.
class _SpyRecipes extends InMemoryMyRecipesRepository {
  int refreshes = 0;
  int clears = 0;

  @override
  Future<void> refresh() async => refreshes++;

  @override
  Future<void> clearLocal() async {
    clears++;
    await super.clearLocal();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await createTempDocumentsDir();
  });

  test('by default recipes come from the server, never from the fixture fake', () {
    final AppServices services = AppServices();

    expect(services.recipeSource, isA<HttpRecipeSource>());
    expect(services.recipeSource, isNot(isA<FakeRecipeSource>()));
    expect(services.myRecipes, isA<HttpMyRecipesRepository>());
  });

  test('the app can import a recipe from a website and add one to a shopping list', () {
    final AppServices services = AppServices();

    expect(services.recipeImporter, isA<RecipeImporter>());
    expect(services.recipeToList, isA<RecipeToListService>());
  });

  test('signing in fetches the account\'s recipes; signing out forgets this device\'s copy', () async {
    final _SpyRecipes recipes = _SpyRecipes();
    final AuthService auth = AuthService(
      api: _SignInApi(),
      sessionTokenStore: SessionTokenStore(store: _MemSecure()),
      accountStore: InMemorySignedInAccountStore(),
      deviceId: () async => 'device-1',
    );
    final AppServices services = AppServices(authService: auth, myRecipesRepository: recipes);
    await recipes.saveOwn(const Recipe(id: 'o1', title: 'Mine', servings: 2, ingredients: <RecipeIngredient>[]));

    await auth.verifyEmailCode('a@example.com', '123456');
    expect(recipes.refreshes, 1);
    expect(recipes.clears, 0);

    await services.authService.signOut();
    expect(recipes.clears, 1);
    expect(recipes.hasAny, isFalse);
  });
}
