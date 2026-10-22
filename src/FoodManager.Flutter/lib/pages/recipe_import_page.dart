import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/recipe.dart';
import '../services/error_reporting_service.dart';
import '../services/my_recipes_repository.dart';
import '../services/recipe_import_parser.dart';
import '../services/recipe_category_service.dart';
import '../services/recipe_importer.dart';
import 'recipe_account_gate.dart';
import 'recipe_form_page.dart';

/// Import a recipe from a website (#76, P4e). The user pastes the address of a recipe page; the
/// phone reads the page itself and fills the New recipe form with what it found (title, ingredients,
/// times, servings and the link) for the user to check, edit and save. The method is not copied: it
/// stays on the site, behind the "View method" link. Every way it can go wrong has its own plain
/// message; the page never shows a broken state.
class RecipeImportPage extends StatefulWidget {
  const RecipeImportPage({
    required this.importer,
    required this.myRecipes,
    this.initialServings = 2,
    this.gate = RecipeAccountGate.open,
    this.ingredientNames,
    this.onError,
    this.categories,
    super.key,
  });

  final RecipeImporter importer;
  final MyRecipesRepository myRecipes;

  /// Servings to start with when the page does not say ("I usually cook for N").
  final int initialServings;
  final RecipeAccountGate gate;
  final Future<List<String>> Function()? ingredientNames;
  final ErrorReporter? onError;
  final RecipeCategoryService? categories;

  @override
  State<RecipeImportPage> createState() => _RecipeImportPageState();
}

class _RecipeImportPageState extends State<RecipeImportPage> {
  final TextEditingController _address = TextEditingController();
  bool _busy = false;
  ImportFailure? _failure;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final ClipboardData? data = await Clipboard.getData(Clipboard.kTextPlain);
    final String text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    setState(() {
      _address.text = text;
      _failure = null;
    });
  }

  Future<void> _import() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _failure = null;
    });
    final ImportResult result = await widget.importer.import(_address.text);
    if (!mounted) return;
    final ImportedRecipe? found = result.recipe;
    if (found == null) {
      setState(() {
        _busy = false;
        _failure = result.failure;
      });
      return;
    }
    setState(() => _busy = false);
    final String note =
        found.servings == null ? " We couldn't find how many it serves, so please check the Serves box." : '';
    await Navigator.of(context).pushReplacement<Recipe, Recipe>(
      MaterialPageRoute<Recipe>(
        builder: (_) => RecipeFormPage(
          myRecipes: widget.myRecipes,
          initialServings: widget.initialServings,
          gate: widget.gate,
          ingredientNames: widget.ingredientNames,
          onError: widget.onError,
          categories: widget.categories,
          prefill: Recipe(
            id: 'import',
            title: found.title,
            servings: found.servings ?? widget.initialServings,
            prepMinutes: found.prepMinutes,
            cookMinutes: found.cookMinutes,
            ingredients: found.ingredients,
            tags: found.tags,
            sourceName: found.sourceName,
            sourceUrl: found.sourceUrl,
            method: found.method,
            imageUrl: found.imageUrl,
          ),
          notice: 'Imported from ${found.sourceName}: the ingredients, times, method and picture, with a link back. '
              'Check everything, then preview and save.$note',
        ),
      ),
    );
  }

  /// For a page that cannot be read: the form, empty, with the link already filled in.
  Future<void> _writeItMyself() async {
    final Uri? link = RecipeImporter.parseAddress(_address.text);
    await Navigator.of(context).pushReplacement<Recipe, Recipe>(
      MaterialPageRoute<Recipe>(
        builder: (_) => RecipeFormPage(
          myRecipes: widget.myRecipes,
          initialServings: widget.initialServings,
          gate: widget.gate,
          ingredientNames: widget.ingredientNames,
          onError: widget.onError,
          categories: widget.categories,
          prefill: link == null
              ? null
              : Recipe(
                  id: 'import',
                  title: '',
                  servings: widget.initialServings,
                  ingredients: const <RecipeIngredient>[],
                  sourceUrl: link.toString(),
                  sourceName: link.host.startsWith('www.') ? link.host.substring(4) : link.host,
                ),
        ),
      ),
    );
  }

  String _message(ImportFailure failure) => switch (failure) {
        ImportFailure.invalidAddress =>
          "That doesn't look like a web address. Paste the link to a recipe page, like example.com/recipe.",
        ImportFailure.unavailable => "Couldn't reach that page. Check your connection and try again.",
        ImportFailure.blocked =>
          "That site doesn't let apps read its pages. You can still write the recipe in yourself.",
        ImportFailure.notARecipe =>
          "We couldn't find a recipe on that page. Try the link to the recipe itself, or write it in yourself.",
      };

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(builder: _content),
    );
  }

  Widget _content(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final ImportFailure? failure = _failure;
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(backgroundColor: colors.canvas, title: const Text('Import a recipe')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: <Widget>[
            Text(
              'Paste the address of a recipe page. We read the ingredients, times and servings so you can '
              'check them, then keep them with a link back to the page.',
              style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('recipe-import-address'),
              controller: _address,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              autocorrect: false,
              onSubmitted: (_) => _import(),
              onChanged: (_) {
                if (_failure != null) setState(() => _failure = null);
              },
              decoration: InputDecoration(
                labelText: 'Recipe web address',
                hintText: 'example.com/recipe',
                suffixIcon: IconButton(
                  key: const Key('recipe-import-paste'),
                  tooltip: 'Paste',
                  icon: const Icon(Icons.content_paste),
                  onPressed: _busy ? null : _paste,
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('recipe-import-go'),
              onPressed: _busy ? null : _import,
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              child: Text(_busy ? 'Reading the page…' : 'Import'),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Center(child: CircularProgressIndicator(key: Key('recipe-import-busy'))),
              ),
            if (failure != null) ...<Widget>[
              const SizedBox(height: 16),
              Container(
                key: const Key('recipe-import-message'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(_message(failure), style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurface)),
                    if (failure == ImportFailure.unavailable)
                      TextButton(
                        key: const Key('recipe-import-retry'),
                        onPressed: _import,
                        child: const Text('Try again'),
                      ),
                    if (failure == ImportFailure.blocked || failure == ImportFailure.notARecipe)
                      TextButton(
                        key: const Key('recipe-import-manual'),
                        onPressed: _writeItMyself,
                        child: const Text('Write it myself'),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
