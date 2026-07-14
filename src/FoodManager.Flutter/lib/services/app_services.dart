import 'ai_categorization_service.dart';
import 'category_repository.dart';
import 'correction_service.dart';
import 'embedder.dart';
import 'settings_service.dart';
import 'shopping_list_repository.dart';

/// A single bundle of app-wide singletons, constructed once in `main()` and
/// threaded down to each tab page. Keeps the app's plumbing simple (plain
/// constructor injection) without pulling in a state-management package for
/// what is otherwise just a handful of long-lived services.
class AppServices {
  AppServices()
      : shoppingListRepository = ShoppingListRepository(),
        settingsService = SettingsService(),
        correctionService = CorrectionService(),
        _embedder = Embedder() {
    categoryRepository = CategoryRepository(shoppingListRepository);
    aiCategorizationService = AiCategorizationService(_embedder);
  }

  final ShoppingListRepository shoppingListRepository;
  late final CategoryRepository categoryRepository;
  final SettingsService settingsService;
  final CorrectionService correctionService;
  final Embedder _embedder;
  late final AiCategorizationService aiCategorizationService;
}
