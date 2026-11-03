import '../models/recipe.dart';
import '../models/recipe_filters.dart';
import 'recipe_service.dart';

/// A [RecipeSource] over a fixed set of fixture recipes, so the Recipes UI can be built and tested
/// before any server exists (P4a). Searches the way the server's first version will: every word of
/// the query must be the start of a word in the title or an ingredient name, case-insensitively.
/// P4c replaces it in `AppServices`; it stays as the test double.
class FakeRecipeSource implements RecipeSource {
  FakeRecipeSource({this.latency = Duration.zero, List<Recipe>? recipes}) : _recipes = recipes ?? fixtureRecipes;

  final List<Recipe> _recipes;

  /// Pretend network delay, so loading states can be seen on a device.
  final Duration latency;

  /// While true every call throws [RecipeSourceUnavailable], like a phone with no signal.
  bool unavailable = false;

  /// How many searches have been served (paging tests read this).
  int searchCount = 0;

  Future<void> _gate() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (unavailable) throw const RecipeSourceUnavailable();
  }

  @override
  Future<RecipePage> search({
    String query = '',
    RecipeFilters filters = const RecipeFilters(),
    int page = 0,
    int pageSize = 10,
  }) async {
    await _gate();
    searchCount++;
    final List<String> words = _words(query);
    final List<Recipe> matching = _recipes.where((Recipe r) => filters.matches(r) && _matchesWords(r, words)).toList();
    final int start = page * pageSize;
    if (start >= matching.length) return const RecipePage(recipes: <Recipe>[], hasMore: false);
    final int end = (start + pageSize).clamp(0, matching.length);
    return RecipePage(recipes: matching.sublist(start, end), hasMore: end < matching.length);
  }

  @override
  Future<Recipe?> get(String id) async {
    await _gate();
    for (final Recipe r in _recipes) {
      if (r.id == id) return r;
    }
    return null;
  }

  static List<String> _words(String text) =>
      text.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((String w) => w.isNotEmpty).toList();

  static bool _matchesWords(Recipe r, List<String> queryWords) {
    if (queryWords.isEmpty) return true;
    final List<String> haystack = <String>[
      ..._words(r.title),
      for (final RecipeIngredient i in r.ingredients) ..._words(i.name)
    ];
    return queryWords.every((String q) => haystack.any((String w) => w.startsWith(q)));
  }
}

RecipeIngredient _i(double? quantity, String? unit, String name) =>
    RecipeIngredient(quantity: quantity, unit: unit, name: name);

Recipe _r(
  String id,
  String title,
  int servings,
  int prep,
  int cook,
  List<String> tags,
  List<RecipeIngredient> ingredients, {
  String site = 'Example Kitchen',
}) =>
    Recipe(
      id: id,
      title: title,
      servings: servings,
      prepMinutes: prep,
      cookMinutes: cook,
      tags: tags,
      ingredients: ingredients,
      sourceName: site,
      sourceUrl: 'https://example.com/recipes/$id',
    );

/// Made-up recipes (facts and a link only, no method text), varied enough to exercise paging and
/// every filter. The links are placeholders, not real pages.
final List<Recipe> fixtureRecipes = <Recipe>[
  _r('fx01', 'Chicken tikka masala', 4, 20, 35, <String>[
    'chicken',
    'gluten-free'
  ], <RecipeIngredient>[
    _i(500, 'g', 'chicken thighs'),
    _i(200, 'ml', 'natural yoghurt'),
    _i(2, 'tbsp', 'tikka paste'),
    _i(400, 'g', 'chopped tomatoes'),
    _i(1, null, 'onion'),
  ]),
  _r('fx02', 'Chicken and rice bake', 4, 15, 45, <String>[
    'chicken',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(400, 'g', 'chicken breast'),
    _i(300, 'g', 'long grain rice'),
    _i(750, 'ml', 'chicken stock'),
    _i(1, null, 'red pepper'),
    _i(2, 'tsp', 'paprika'),
  ]),
  _r('fx03', 'Lemon roast chicken', 4, 15, 90, <String>[
    'chicken',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(1.5, 'kg', 'whole chicken'),
    _i(2, null, 'lemons'),
    _i(4, null, 'garlic cloves'),
    _i(1, 'tbsp', 'olive oil'),
    _i(1, 'bunch', 'thyme'),
  ]),
  _r('fx04', 'Thai green curry', 4, 15, 25, <String>[
    'chicken',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(400, 'ml', 'coconut milk'),
    _i(3, 'tbsp', 'green curry paste'),
    _i(400, 'g', 'chicken breast'),
    _i(150, 'g', 'green beans'),
    _i(1, 'tbsp', 'fish sauce'),
  ]),
  _r('fx05', 'Chickpea and spinach curry', 4, 10, 25, <String>[
    'beans',
    'vegan',
    'vegetarian',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(2, 'tin', 'chickpeas'),
    _i(200, 'g', 'spinach'),
    _i(400, 'ml', 'coconut milk'),
    _i(2, 'tbsp', 'curry powder'),
    _i(1, null, 'onion'),
  ]),
  _r('fx06', 'Spaghetti bolognese', 4, 15, 60, <String>[
    'beef',
    'pasta',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(500, 'g', 'beef mince'),
    _i(350, 'g', 'spaghetti'),
    _i(400, 'g', 'chopped tomatoes'),
    _i(1, null, 'carrot'),
    _i(1, null, 'onion'),
  ]),
  _r('fx07', 'Beef chilli', 6, 15, 90, <String>[
    'beef',
    'beans',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(600, 'g', 'beef mince'),
    _i(400, 'g', 'kidney beans'),
    _i(400, 'g', 'chopped tomatoes'),
    _i(2, 'tsp', 'chilli powder'),
    _i(1, null, 'onion'),
  ]),
  _r('fx08', 'Beef stir fry', 2, 10, 10, <String>[
    'beef',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(300, 'g', 'beef strips'),
    _i(1, null, 'pepper'),
    _i(2, 'tbsp', 'soy sauce'),
    _i(1, 'tbsp', 'sesame oil'),
    _i(200, 'g', 'noodles'),
  ]),
  _r('fx09', 'Pork and apple sausage casserole', 4, 15, 50, <String>[
    'pork',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(8, null, 'pork sausages'),
    _i(2, null, 'apples'),
    _i(1, null, 'onion'),
    _i(500, 'ml', 'apple juice'),
    _i(2, 'tbsp', 'wholegrain mustard'),
  ]),
  _r('fx10', 'Sticky pork belly bites', 4, 10, 40, <String>[
    'pork',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(600, 'g', 'pork belly'),
    _i(3, 'tbsp', 'honey'),
    _i(2, 'tbsp', 'soy sauce'),
    _i(1, null, 'orange'),
  ]),
  _r('fx11', 'Pulled pork tacos', 6, 20, 240, <String>[
    'pork',
    'gluten-free'
  ], <RecipeIngredient>[
    _i(1.5, 'kg', 'pork shoulder'),
    _i(12, null, 'corn tortillas'),
    _i(1, null, 'lime'),
    _i(2, 'tsp', 'smoked paprika'),
    _i(1, null, 'red onion'),
  ]),
  _r('fx12', 'Baked salmon with greens', 2, 10, 20, <String>[
    'fish',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(2, null, 'salmon fillets'),
    _i(200, 'g', 'tenderstem broccoli'),
    _i(1, null, 'lemon'),
    _i(1, 'tbsp', 'olive oil'),
  ]),
  _r('fx13', 'Fish pie', 4, 25, 40, <String>[
    'fish'
  ], <RecipeIngredient>[
    _i(600, 'g', 'white fish'),
    _i(800, 'g', 'potatoes'),
    _i(300, 'ml', 'milk'),
    _i(30, 'g', 'butter'),
    _i(100, 'g', 'frozen peas'),
  ]),
  _r('fx14', 'Prawn linguine', 2, 10, 15, <String>[
    'fish',
    'pasta'
  ], <RecipeIngredient>[
    _i(200, 'g', 'linguine'),
    _i(250, 'g', 'king prawns'),
    _i(2, null, 'garlic cloves'),
    _i(1, null, 'chilli'),
    _i(1, null, 'lemon'),
  ]),
  _r('fx15', 'Tuna pasta bake', 4, 10, 30, <String>[
    'fish',
    'pasta'
  ], <RecipeIngredient>[
    _i(300, 'g', 'penne'),
    _i(2, 'tin', 'tuna'),
    _i(400, 'ml', 'cheese sauce'),
    _i(100, 'g', 'sweetcorn'),
  ]),
  _r('fx16', 'Tomato and basil pasta', 2, 5, 15, <String>[
    'pasta',
    'vegetarian',
    'vegan',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(200, 'g', 'penne'),
    _i(400, 'g', 'cherry tomatoes'),
    _i(1, 'handful', 'basil'),
    _i(2, null, 'garlic cloves'),
  ]),
  _r('fx17', 'Mac and cheese', 4, 10, 30, <String>[
    'pasta',
    'vegetarian'
  ], <RecipeIngredient>[
    _i(300, 'g', 'macaroni'),
    _i(250, 'g', 'cheddar'),
    _i(500, 'ml', 'milk'),
    _i(40, 'g', 'butter'),
    _i(40, 'g', 'plain flour'),
  ]),
  _r('fx18', 'Black bean burritos', 4, 15, 15, <String>[
    'beans',
    'vegetarian',
    'vegan',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(2, 'tin', 'black beans'),
    _i(4, null, 'tortilla wraps'),
    _i(1, null, 'avocado'),
    _i(1, null, 'red pepper'),
    _i(1, null, 'lime'),
  ]),
  _r('fx19', 'Lentil dal', 4, 10, 30, <String>[
    'beans',
    'vegetarian',
    'vegan',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(250, 'g', 'red lentils'),
    _i(400, 'ml', 'coconut milk'),
    _i(1, 'tbsp', 'ground turmeric'),
    _i(2, null, 'garlic cloves'),
    _i(1, 'thumb', 'ginger'),
  ]),
  _r('fx20', 'Vegetable stir fry with tofu', 2, 10, 10, <String>[
    'vegetarian',
    'vegan',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(200, 'g', 'firm tofu'),
    _i(1, null, 'pepper'),
    _i(100, 'g', 'mangetout'),
    _i(2, 'tbsp', 'soy sauce'),
    _i(200, 'g', 'noodles'),
  ]),
  _r('fx21', 'Shakshuka', 2, 5, 20, <String>[
    'vegetarian',
    'gluten-free',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(4, null, 'eggs'),
    _i(400, 'g', 'chopped tomatoes'),
    _i(1, null, 'red pepper'),
    _i(1, 'tsp', 'cumin'),
  ]),
  _r('fx22', 'Mushroom risotto', 4, 10, 35, <String>[
    'vegetarian',
    'gluten-free'
  ], <RecipeIngredient>[
    _i(300, 'g', 'arborio rice'),
    _i(250, 'g', 'mushrooms'),
    _i(1, 'litre', 'vegetable stock'),
    _i(50, 'g', 'parmesan'),
    _i(1, null, 'onion'),
  ]),
  _r('fx23', 'Overnight oats', 1, 5, 0, <String>[
    'vegetarian'
  ], <RecipeIngredient>[
    _i(50, 'g', 'rolled oats'),
    _i(150, 'ml', 'milk'),
    _i(1, 'tbsp', 'honey'),
    _i(1, 'handful', 'berries'),
  ]),
  _r('fx24', 'Jacket potato with beans', 2, 5, 60, <String>[
    'beans',
    'vegetarian'
  ], <RecipeIngredient>[
    _i(2, null, 'baking potatoes'),
    _i(1, 'tin', 'baked beans'),
    _i(50, 'g', 'cheddar'),
    _i(15, 'g', 'butter'),
  ]),
  _r('fx25', 'Egg fried rice', 2, 5, 10, <String>[
    'vegetarian',
    'dairy-free'
  ], <RecipeIngredient>[
    _i(300, 'g', 'cooked rice'),
    _i(2, null, 'eggs'),
    _i(100, 'g', 'frozen peas'),
    _i(2, 'tbsp', 'soy sauce'),
  ]),
  // The one fixture that links to a real page, so "Show directions" can be tried end to end. The
  // facts (ingredients, servings) are copied; the method is not stored, it is fetched on demand.
  const Recipe(
    id: 'fx26',
    title: 'Best Yorkshire puddings',
    servings: 8,
    tags: <String>['vegetarian'],
    ingredients: <RecipeIngredient>[
      RecipeIngredient(quantity: 140, unit: 'g', name: 'plain flour'),
      RecipeIngredient(quantity: 4, name: 'eggs'),
      RecipeIngredient(quantity: 200, unit: 'ml', name: 'milk'),
      RecipeIngredient(name: 'sunflower oil for cooking'),
    ],
    sourceName: 'BBC Good Food',
    sourceUrl: 'https://www.bbcgoodfood.com/recipes/best-yorkshire-puddings',
  ),
];
