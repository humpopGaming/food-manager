import 'ingredient_parser.dart';
import 'recipe.dart';

/// One ingredient row of the New recipe form, exactly as typed.
class IngredientInput {
  const IngredientInput({this.quantity = '', this.unit = '', this.name = ''});

  final String quantity;
  final String unit;
  final String name;

  bool get isBlank => quantity.trim().isEmpty && unit.trim().isEmpty && name.trim().isEmpty;
}

/// The outcome of checking the form: a [recipe] when [ok], otherwise [errors] keyed by field
/// (`title`, `servings`, `ingredients`, `prep`, `cook`, `sourceUrl`, `ingredient-<row>`), each a
/// short plain message to show beside that field.
class RecipeDraftResult {
  const RecipeDraftResult.valid(Recipe this.recipe) : errors = const <String, String>{};
  const RecipeDraftResult.invalid(this.errors) : recipe = null;

  final Recipe? recipe;
  final Map<String, String> errors;

  bool get ok => recipe != null;
}

const int maxRecipeServings = 24;
const int _maxMinutes = 24 * 60;
const int _maxTags = 10;

/// Checks what the user typed and builds the [Recipe]. Pure, so the rules are tested without a
/// screen. Title, servings and at least one ingredient are required.
RecipeDraftResult validateRecipeDraft({
  required String id,
  required String title,
  required String servings,
  required List<IngredientInput> ingredients,
  String prep = '',
  String cook = '',
  String method = '',
  String notes = '',
  String tags = '',
  String sourceUrl = '',
  String imageUrl = '',
}) {
  final Map<String, String> errors = <String, String>{};

  final String cleanTitle = title.trim();
  if (cleanTitle.isEmpty) errors['title'] = 'Give the recipe a name';

  final int? servingsValue = int.tryParse(servings.trim());
  if (servings.trim().isEmpty) {
    errors['servings'] = 'How many does it serve?';
  } else if (servingsValue == null || servingsValue < 1 || servingsValue > maxRecipeServings) {
    errors['servings'] = 'Use a whole number from 1 to $maxRecipeServings';
  }

  int? minutes(String text, String key) {
    if (text.trim().isEmpty) return null;
    final int? v = int.tryParse(text.trim());
    if (v == null || v < 0 || v > _maxMinutes) {
      errors[key] = 'Use whole minutes, like 20';
      return null;
    }
    return v;
  }

  final int? prepMinutes = minutes(prep, 'prep');
  final int? cookMinutes = minutes(cook, 'cook');

  final List<RecipeIngredient> rows = <RecipeIngredient>[];
  for (int i = 0; i < ingredients.length; i++) {
    final IngredientInput row = ingredients[i];
    if (row.isBlank) continue;
    final String name = row.name.trim();
    final String unit = row.unit.trim();
    final double? quantity = parseQuantityText(row.quantity);
    if (name.isEmpty) {
      errors['ingredient-$i'] = 'Add a name for this ingredient';
    } else if (row.quantity.trim().isNotEmpty && quantity == null) {
      errors['ingredient-$i'] = 'The amount should be a number, like 2 or 1/2';
    } else {
      rows.add(RecipeIngredient(quantity: quantity, unit: unit.isEmpty ? null : unit, name: name));
    }
  }
  if (rows.isEmpty && !errors.keys.any((String k) => k.startsWith('ingredient-'))) {
    errors['ingredients'] = 'Add at least one ingredient';
  }

  String? link;
  String? siteName;
  final String rawLink = sourceUrl.trim();
  if (rawLink.isNotEmpty) {
    final Uri? uri = Uri.tryParse(rawLink.contains('://') ? rawLink : 'https://$rawLink');
    final bool web = uri != null && (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.contains('.');
    if (!web || rawLink.contains(' ')) {
      errors['sourceUrl'] = 'Use a web address, like example.com/recipe';
    } else {
      link = uri.toString();
      siteName = uri.host.startsWith('www.') ? uri.host.substring(4) : uri.host;
    }
  }

  // Not a field the user types: it comes from an import, so a bad one is simply left out.
  String? picture;
  final Uri? pictureUri = Uri.tryParse(imageUrl.trim());
  if (pictureUri != null &&
      (pictureUri.scheme == 'https' || pictureUri.scheme == 'http') &&
      pictureUri.host.contains('.')) {
    picture = pictureUri.toString();
  }

  if (errors.isNotEmpty) return RecipeDraftResult.invalid(errors);

  final List<String> tagList = <String>[];
  for (final String t in tags.split(',')) {
    final String tag = t.trim();
    final bool repeat = tagList.any((String x) => x.toLowerCase() == tag.toLowerCase());
    if (tag.isNotEmpty && !repeat && tagList.length < _maxTags) tagList.add(tag);
  }

  return RecipeDraftResult.valid(Recipe(
    id: id,
    title: cleanTitle,
    prepMinutes: prepMinutes,
    cookMinutes: cookMinutes,
    servings: servingsValue!,
    ingredients: rows,
    tags: tagList,
    sourceName: siteName,
    sourceUrl: link,
    imageUrl: picture,
    method: method.trim().isEmpty ? null : method.trim(),
    notes: notes.trim().isEmpty ? null : notes.trim(),
  ));
}
