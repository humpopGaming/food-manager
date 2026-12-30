import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../design/design.dart';
import '../models/ingredient_parser.dart';
import '../models/recipe.dart';
import '../models/recipe_category.dart';
import '../models/recipe_list_filter.dart';
import '../models/recipe_draft.dart';
import '../services/error_reporting_service.dart';
import '../services/my_recipes_repository.dart';
import '../services/recipe_category_service.dart';
import 'recipe_account_gate.dart';
import 'recipe_categories_page.dart' show RecipeCategoriesPage;
import 'recipe_widgets.dart' show isOfflineError, showRecipeWriteFailure;

/// What the edit drawer closed with: the recipe as saved, or that it was deleted.
class RecipeEditOutcome {
  const RecipeEditOutcome({this.saved, this.deleted = false});

  final Recipe? saved;
  final bool deleted;
}

/// Opens [recipe] for editing in a bottom drawer, the way a Shopping List Item opens on double-tap.
/// Null if dismissed without saving.
Future<RecipeEditOutcome?> showRecipeEditSheet(
  BuildContext context, {
  required Recipe recipe,
  required MyRecipesRepository myRecipes,
  RecipeAccountGate gate = RecipeAccountGate.open,
  Future<List<String>> Function()? ingredientNames,
  ErrorReporter? onError,
  RecipeCategoryService? categories,
}) {
  return showFmBottomSheet<RecipeEditOutcome>(
    context,
    builder: (_) => RecipeFormPage(
      myRecipes: myRecipes,
      existing: recipe,
      gate: gate,
      ingredientNames: ingredientNames,
      onError: onError,
      categories: categories,
      sheet: true,
    ),
  );
}

/// One editable ingredient line: three text boxes and their focus.
class _Row {
  _Row({String quantity = '', String unit = '', String name = ''})
      : quantity = TextEditingController(text: quantity),
        unit = TextEditingController(text: unit),
        name = TextEditingController(text: name),
        nameFocus = FocusNode();

  final TextEditingController quantity;
  final TextEditingController unit;
  final TextEditingController name;
  final FocusNode nameFocus;

  bool get isBlank => quantity.text.trim().isEmpty && unit.text.trim().isEmpty && name.text.trim().isEmpty;

  IngredientInput get input => IngredientInput(quantity: quantity.text, unit: unit.text, name: name.text);

  void dispose() {
    quantity.dispose();
    unit.dispose();
    name.dispose();
    nameFocus.dispose();
  }
}

/// The New recipe / Edit recipe form (#76, P4b). Title, servings and at least one ingredient are
/// required. "Preview" checks the form and shows the recipe as it will be kept; "Save recipe" stores it
/// on the device (it works with no connection) and pops with the saved [Recipe]. Saving needs a
/// signed-in account, asked through [gate]. Pages bind only: the rules live in `validateRecipeDraft`
/// and the storage in [MyRecipesRepository].
class RecipeFormPage extends StatefulWidget {
  const RecipeFormPage({
    required this.myRecipes,
    this.existing,
    this.prefill,
    this.notice,
    this.initialServings = 2,
    this.gate = RecipeAccountGate.open,
    this.ingredientNames,
    this.onError,
    this.categories,
    this.sheet = false,
    super.key,
  });

  final MyRecipesRepository myRecipes;

  /// The recipe being edited, or null for a new one.
  final Recipe? existing;

  /// A new recipe that starts filled in (an import), still saved as a new one. Ignored when
  /// [existing] is given.
  final Recipe? prefill;

  /// A message shown above the form, such as what an import could and could not read.
  final String? notice;

  /// Servings a new recipe starts with ("I usually cook for N").
  final int initialServings;
  final RecipeAccountGate gate;

  /// Item names offered while typing an ingredient name. Loaded once, in the background; the form
  /// works without them.
  final Future<List<String>> Function()? ingredientNames;
  final ErrorReporter? onError;

  /// The categories offered as one-tap choices (and where a new one is added). Without one the form
  /// offers the defaults only.
  final RecipeCategoryService? categories;

  /// Edit mode as a bottom drawer (see [showRecipeEditSheet]) instead of a full page.
  final bool sheet;

  @override
  State<RecipeFormPage> createState() => _RecipeFormPageState();
}

class _RecipeFormPageState extends State<RecipeFormPage> {
  /// What the fields start with: the recipe being edited, else an import's draft, else nothing.
  Recipe? get _start => widget.existing ?? widget.prefill;

  late final String _id = widget.existing?.id ?? 'own-${const Uuid().v4()}';
  late final TextEditingController _title = TextEditingController(text: _start?.title ?? '');
  late final TextEditingController _servings =
      TextEditingController(text: '${_start?.servings ?? widget.initialServings}');
  late final TextEditingController _prep = TextEditingController(text: '${_start?.prepMinutes ?? ''}');
  late final TextEditingController _cook = TextEditingController(text: '${_start?.cookMinutes ?? ''}');
  late final TextEditingController _method = TextEditingController(text: _start?.method ?? '');
  late final TextEditingController _notes = TextEditingController(text: _start?.notes ?? '');
  late final TextEditingController _tags = TextEditingController(text: _start?.tags.join(', ') ?? '');
  late final TextEditingController _source = TextEditingController(text: _start?.sourceUrl ?? '');
  late final List<_Row> _rows = _initialRows();
  late final RecipeCategoryService _categories = widget.categories ?? RecipeCategoryService();

  Map<String, String> _errors = const <String, String>{};
  Recipe? _preview;
  bool _saving = false;
  List<String> _names = const <String>[];

  List<_Row> _initialRows() {
    final Recipe? r = _start;
    if (r == null || r.ingredients.isEmpty) return <_Row>[_Row(), _Row(), _Row()];
    return <_Row>[
      for (final RecipeIngredient i in r.ingredients)
        _Row(quantity: i.quantity == null ? '' : _plain(i.quantity!), unit: i.unit ?? '', name: i.name),
    ];
  }

  /// 1.5 -> "1.5", 2.0 -> "2": what the amount box should show when editing.
  static String _plain(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  @override
  void initState() {
    super.initState();
    // The one-tap tag chips show what is typed in the tags box.
    _tags.addListener(() {
      if (mounted) setState(() {});
    });
    final Future<List<String>> Function()? load = widget.ingredientNames;
    if (load != null) unawaited(_loadNames(load));
  }

  Future<void> _loadNames(Future<List<String>> Function() load) async {
    try {
      final List<String> names = await load();
      if (mounted) setState(() => _names = names);
    } catch (e, st) {
      // Suggestions are a nicety; the form works without them.
      widget.onError?.call(e, st, 'recipes.ingredientNames');
    }
  }

  @override
  void dispose() {
    for (final TextEditingController c in <TextEditingController>[
      _title, _servings, _prep, _cook, _method, _notes, _tags, _source, //
    ]) {
      c.dispose();
    }
    for (final _Row r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  RecipeDraftResult _validate() => validateRecipeDraft(
        id: _id,
        title: _title.text,
        servings: _servings.text,
        prep: _prep.text,
        cook: _cook.text,
        method: _method.text,
        notes: _notes.text,
        tags: _tags.text,
        sourceUrl: _source.text,
        imageUrl: _start?.imageUrl ?? '',
        ingredients: <IngredientInput>[for (final _Row r in _rows) r.input],
      );

  void _showPreview() {
    final RecipeDraftResult result = _validate();
    setState(() {
      _errors = result.errors;
      _preview = result.recipe;
    });
  }

  Future<void> _save({bool outcome = false}) async {
    final Recipe? recipe = _preview;
    if (recipe == null || _saving) return;
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    if (!await widget.gate.ensureSignedIn(context, what: 'save recipes')) return;
    setState(() => _saving = true);
    try {
      await widget.myRecipes.saveOwn(recipe);
    } catch (e, st) {
      if (!isOfflineError(e)) widget.onError?.call(e, st, 'recipes.saveOwn');
      if (mounted) setState(() => _saving = false);
      showRecipeWriteFailure(
        messenger,
        e,
        fallback: "Couldn't save your recipe. Please try again.",
        what: 'your recipe',
        retry: () {
          if (mounted) unawaited(_save(outcome: outcome));
        },
      );
      return;
    }
    if (mounted) navigator.pop(outcome ? RecipeEditOutcome(saved: recipe) : recipe);
  }

  void _addRow() => setState(() => _rows.add(_Row()));

  void _removeRow(int index) {
    final _Row removed = _rows[index];
    setState(() {
      _rows.removeAt(index);
      if (_rows.isEmpty) _rows.add(_Row());
    });
    _disposeAfterFrame(<_Row>[removed]);
  }

  /// The removed rows' text boxes are still on screen for this frame, so they are disposed after it.
  void _disposeAfterFrame(List<_Row> rows) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final _Row r in rows) {
        r.dispose();
      }
    });
  }

  Future<void> _pasteList() async {
    final String? pasted = await showDialog<String>(context: context, builder: (_) => const _PasteDialog());
    if (pasted == null || !mounted) return;
    final List<RecipeIngredient> parsed = splitPastedIngredients(pasted);
    if (parsed.isEmpty) return;
    final List<_Row> blanks = _rows.where((_Row r) => r.isBlank).toList();
    setState(() {
      // Fill the empty rows first, so the form does not grow a pile of blanks.
      _rows.removeWhere(blanks.contains);
      for (final RecipeIngredient i in parsed) {
        _rows.add(_Row(quantity: i.quantity == null ? '' : _plain(i.quantity!), unit: i.unit ?? '', name: i.name));
      }
    });
    _disposeAfterFrame(blanks);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(builder: _content),
    );
  }

  Widget _content(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    if (widget.sheet) return _sheetContent(context, colors);
    final bool previewing = _preview != null;
    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        title: Text(previewing ? 'Check your recipe' : (widget.existing == null ? 'New recipe' : 'Edit recipe')),
      ),
      body: SafeArea(
        child: previewing ? _previewBody(colors, _preview!) : _formBody(colors),
      ),
    );
  }

  // ── The Edit drawer ────────────────────────────────────────────────────────

  /// Edit mode: the same drawer the shopping list uses for an Item (double-tap to open): a handle, a
  /// title, the fields, then Save Changes and Delete Recipe. No preview step; saving writes straight away.
  Widget _sheetContent(BuildContext context, FmColorScheme colors) {
    final MediaQueryData media = MediaQuery.of(context);
    return FmBottomSheet(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: (media.size.height - media.viewInsets.bottom) * 0.88),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                'Edit Recipe',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface),
              ),
            ),
            Flexible(child: _formBody(colors, showPreviewButton: false)),
            Container(
              padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 24)),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                border: Border(top: BorderSide(color: colors.surfaceContainer)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Material(
                    color: _saving ? colors.primaryContainer.withValues(alpha: 0.4) : colors.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      key: const Key('recipe-edit-save'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: _saving ? null : _saveEdit,
                      child: Container(
                        height: 48,
                        alignment: Alignment.center,
                        child: Text(
                          'Save Changes',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.onPrimary),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  InkWell(
                    key: const Key('recipe-edit-delete'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: _saving ? null : _delete,
                    child: Container(
                      height: 48,
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Icon(Icons.delete_outline, size: 18, color: colors.red),
                          const SizedBox(width: 6),
                          Text(
                            'Delete Recipe',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.red),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveEdit() async {
    final RecipeDraftResult result = _validate();
    if (!result.ok) {
      setState(() => _errors = result.errors);
      return;
    }
    _preview = result.recipe;
    await _save(outcome: true);
  }

  Future<void> _delete() async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final NavigatorState navigator = Navigator.of(context);
    final bool? sure = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        key: const Key('recipe-delete-dialog'),
        title: const Text('Delete this recipe?'),
        content: Text('"${widget.existing?.title ?? ''}" will be removed from My recipes.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          TextButton(
            key: const Key('recipe-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Delete', style: TextStyle(color: context.fmColors.red)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _performDelete(messenger, navigator);
  }

  Future<void> _performDelete(ScaffoldMessengerState messenger, NavigatorState navigator) async {
    try {
      await widget.myRecipes.deleteOwn(_id);
    } catch (e, st) {
      if (!isOfflineError(e)) widget.onError?.call(e, st, 'recipes.deleteOwn');
      showRecipeWriteFailure(
        messenger,
        e,
        fallback: "Couldn't delete the recipe. Please try again.",
        what: 'the deletion',
        retry: () {
          if (navigator.mounted) unawaited(_performDelete(messenger, navigator));
        },
      );
      return;
    }
    navigator.pop(const RecipeEditOutcome(deleted: true));
  }

  // ── The form ───────────────────────────────────────────────────────────────

  /// Tags offered one tap each: when a recipe suits and which diets it is suitable for (only what the
  /// user says, never a guess). The Meal Planner reads them. Categories are offered separately above.
  static const List<String> _quickTagOptions = recipeQuickTags;

  List<String> _tagList() => <String>[
        for (final String t in _tags.text.split(','))
          if (t.trim().isNotEmpty) t.trim(),
      ];

  void _toggleTag(String tag) {
    final List<String> tags = _tagList();
    final int at = tags.indexWhere((String t) => t.toLowerCase() == tag.toLowerCase());
    setState(() {
      if (at >= 0) {
        tags.removeAt(at);
      } else {
        tags.add(tag);
      }
      _tags.text = tags.join(', ');
    });
  }

  Future<void> _newCategory() async {
    final String? typed = await showDialog<String>(context: context, builder: (_) => const _NewCategoryDialog());
    if (typed == null || !mounted) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    final String clean = fmTitleCase(typed.trim().replaceAll(RegExp(r'\s+'), ' '));
    final RecipeCategoryAdd result = await _categories.add(clean, defaultRecipeCategoryIcon);
    if (!mounted) return;
    if (result == RecipeCategoryAdd.added) {
      // Ticked straight away: the user made it for this recipe.
      if (!_tagList().any((String t) => t.toLowerCase() == clean.toLowerCase())) _toggleTag(clean);
    } else if (result == RecipeCategoryAdd.duplicate) {
      // The same name is already a category: just tick it.
      final String existing = _categories.categories.value
          .firstWhere((RecipeCategory c) => c.name.toLowerCase() == clean.toLowerCase())
          .name;
      if (!_tagList().any((String t) => t.toLowerCase() == existing.toLowerCase())) _toggleTag(existing);
    } else {
      messenger?.showSnackBar(SnackBar(content: Text(RecipeCategoriesPage.addMessage(result))));
    }
  }

  /// A title over a single row of chips that scrolls sideways, like the list filters, so a long set
  /// of choices never takes more than one line of the form.
  Widget _chipRow(FmColorScheme colors, {required String title, required Key rowKey, required List<Widget> chips}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: _heading(colors).copyWith(fontSize: 14)),
        SingleChildScrollView(
          key: rowKey,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (int i = 0; i < chips.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 8),
                chips[i],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _categoryChips(FmColorScheme colors) {
    return ValueListenableBuilder<List<RecipeCategory>>(
      valueListenable: _categories.categories,
      builder: (BuildContext context, List<RecipeCategory> list, Widget? child) {
        final Set<String> on = <String>{for (final String t in _tagList()) t.toLowerCase()};
        return _chipRow(
          colors,
          title: 'Categories',
          rowKey: const Key('recipe-form-categories-row'),
          chips: <Widget>[
            // First, so a new category is always one tap away however many there are.
            Semantics(
              label: 'New category',
              button: true,
              excludeSemantics: true,
              child: FmChip(key: const Key('recipe-form-category-new'), label: '＋', onTap: _newCategory),
            ),
            for (final RecipeCategory category in list)
              FmChip(
                key: Key('recipe-form-category-${category.name.toLowerCase()}'),
                label: '${category.icon} ${category.name}',
                selected: on.contains(category.name.toLowerCase()),
                onTap: () => _toggleTag(category.name),
              ),
          ],
        );
      },
    );
  }

  Widget _quickTags(FmColorScheme colors) {
    final Set<String> on = <String>{for (final String t in _tagList()) t.toLowerCase()};
    return _chipRow(
      colors,
      title: 'Meal and diet',
      rowKey: const Key('recipe-form-diet-row'),
      chips: <Widget>[
        for (final String tag in _quickTagOptions)
          FmChip(
            key: Key('recipe-form-tag-${tag.toLowerCase()}'),
            label: tag,
            selected: on.contains(tag.toLowerCase()),
            onTap: () => _toggleTag(tag),
          ),
      ],
    );
  }

  Widget _formBody(FmColorScheme colors, {bool showPreviewButton = true}) {
    return ListView(
      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 32)),
      children: <Widget>[
        if (widget.notice != null)
          Container(
            key: const Key('recipe-form-notice'),
            margin: context.fmDense(const EdgeInsets.only(bottom: 12)),
            padding: context.fmDense(const EdgeInsets.all(12)),
            decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(Icons.info_outline, size: 18, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(widget.notice!, style: TextStyle(fontSize: 13, height: 1.4, color: colors.onSurface)),
                ),
              ],
            ),
          ),
        _field('recipe-form-title', _title, 'Name', error: 'title', capitalise: true),
        SizedBox(height: context.fmSpace(12)),
        _categoryChips(colors),
        const SizedBox(height: 4),
        _quickTags(colors),
        SizedBox(height: context.fmSpace(12)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(child: _field('recipe-form-servings', _servings, 'Serves', error: 'servings', number: true)),
            const SizedBox(width: 8),
            Expanded(child: _field('recipe-form-prep', _prep, 'Prep (min)', error: 'prep', number: true)),
            const SizedBox(width: 8),
            Expanded(child: _field('recipe-form-cook', _cook, 'Cook (min)', error: 'cook', number: true)),
          ],
        ),
        SizedBox(height: context.fmSpace(20)),
        Text('Ingredients', style: _heading(colors)),
        SizedBox(height: context.fmSpace(8)),
        for (int i = 0; i < _rows.length; i++) _ingredientRow(colors, i),
        if (_errors['ingredients'] != null)
          Padding(
            padding: context.fmDense(const EdgeInsets.only(bottom: 8)),
            child: Text(_errors['ingredients']!, style: TextStyle(fontSize: 13, color: colors.red)),
          ),
        Wrap(
          spacing: 8,
          children: <Widget>[
            TextButton.icon(
              key: const Key('recipe-form-add-ingredient'),
              onPressed: _addRow,
              icon: const Icon(Icons.add),
              label: const Text('Add ingredient'),
            ),
            TextButton.icon(
              key: const Key('recipe-form-paste'),
              onPressed: _pasteList,
              icon: const Icon(Icons.content_paste),
              label: const Text('Paste a list'),
            ),
          ],
        ),
        SizedBox(height: context.fmSpace(16)),
        _field('recipe-form-method', _method, 'Method (optional)', lines: 6, capitalise: true),
        SizedBox(height: context.fmSpace(12)),
        _field('recipe-form-notes', _notes, 'Notes (optional)', lines: 3, capitalise: true),
        SizedBox(height: context.fmSpace(12)),
        _field('recipe-form-tags', _tags, 'Tags (optional, separated by commas)'),
        SizedBox(height: context.fmSpace(12)),
        _field('recipe-form-source', _source, 'Source link (optional)', error: 'sourceUrl', url: true),
        SizedBox(height: context.fmSpace(24)),
        if (showPreviewButton)
          FilledButton(
            key: const Key('recipe-form-preview'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: _showPreview,
            child: const Text('Preview'),
          ),
      ],
    );
  }

  TextStyle _heading(FmColorScheme colors) =>
      TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface);

  Widget _field(
    String key,
    TextEditingController controller,
    String label, {
    String? error,
    int lines = 1,
    bool number = false,
    bool url = false,
    bool capitalise = false,
  }) {
    return TextField(
      key: Key(key),
      controller: controller,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 4,
      keyboardType: number
          ? TextInputType.number
          : url
              ? TextInputType.url
              : (lines > 1 ? TextInputType.multiline : TextInputType.text),
      textCapitalization: capitalise ? TextCapitalization.sentences : TextCapitalization.none,
      decoration: InputDecoration(labelText: label, errorText: error == null ? null : _errors[error], errorMaxLines: 2),
    );
  }

  Widget _ingredientRow(FmColorScheme colors, int i) {
    final _Row row = _rows[i];
    final String? error = _errors['ingredient-$i'];
    return Padding(
      padding: context.fmDense(const EdgeInsets.only(bottom: 12)),
      child: Container(
        padding: context.fmDense(const EdgeInsets.fromLTRB(12, 8, 4, 8)),
        decoration: BoxDecoration(color: colors.surfaceContainerLowest, borderRadius: BorderRadius.circular(16)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                SizedBox(
                  width: 80,
                  child: TextField(
                    key: Key('recipe-form-qty-$i'),
                    controller: row.quantity,
                    keyboardType: TextInputType.text,
                    decoration: const InputDecoration(labelText: 'Amount'),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 110,
                  child: TextField(
                    key: Key('recipe-form-unit-$i'),
                    controller: row.unit,
                    decoration: const InputDecoration(labelText: 'Unit'),
                  ),
                ),
                const Spacer(),
                IconButton(
                  key: Key('recipe-form-remove-$i'),
                  tooltip: 'Remove ingredient',
                  onPressed: () => _removeRow(i),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            SizedBox(height: context.fmSpace(8)),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _nameField(i, row, error),
            ),
          ],
        ),
      ),
    );
  }

  Widget _nameField(int i, _Row row, String? error) {
    final InputDecoration decoration = InputDecoration(labelText: 'Ingredient', errorText: error, errorMaxLines: 2);
    if (_names.isEmpty) {
      return TextField(
        key: Key('recipe-form-name-$i'),
        controller: row.name,
        focusNode: row.nameFocus,
        textCapitalization: TextCapitalization.none,
        decoration: decoration,
      );
    }
    return RawAutocomplete<String>(
      textEditingController: row.name,
      focusNode: row.nameFocus,
      optionsBuilder: (TextEditingValue value) {
        final String typed = value.text.trim().toLowerCase();
        if (typed.length < 2) return const Iterable<String>.empty();
        return _names.where((String n) => n.toLowerCase().contains(typed)).take(5);
      },
      fieldViewBuilder: (BuildContext context, TextEditingController c, FocusNode f, VoidCallback onSubmit) =>
          TextField(key: Key('recipe-form-name-$i'), controller: c, focusNode: f, decoration: decoration),
      optionsViewBuilder: (BuildContext context, AutocompleteOnSelected<String> onSelected, Iterable<String> options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240, maxWidth: 320),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: <Widget>[
                  for (final String option in options) ListTile(title: Text(option), onTap: () => onSelected(option)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── The preview ────────────────────────────────────────────────────────────

  Widget _previewBody(FmColorScheme colors, Recipe recipe) {
    final TextStyle body = TextStyle(fontSize: 15, color: colors.onSurface, height: 1.45);
    final List<String> times = <String>[
      if (recipe.prepMinutes != null) 'Prep ${recipe.prepMinutes} min',
      if (recipe.cookMinutes != null) 'Cook ${recipe.cookMinutes} min',
    ];
    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            key: const Key('recipe-form-preview-body'),
            padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 16)),
            children: <Widget>[
              Text(
                recipe.title,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: colors.onSurface, height: 1.2),
              ),
              const SizedBox(height: 4),
              Text(
                <String>['Serves ${recipe.servings}', ...times].join(' · '),
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              SizedBox(height: context.fmSpace(16)),
              Text('Ingredients', style: _heading(colors)),
              const SizedBox(height: 4),
              for (final RecipeIngredient i in recipe.ingredients)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '• ${i.text(fromServings: recipe.servings, toServings: recipe.servings)}',
                    style: body,
                  ),
                ),
              if (recipe.method != null) ...<Widget>[
                SizedBox(height: context.fmSpace(16)),
                Text('Method', style: _heading(colors)),
                const SizedBox(height: 4),
                Text(recipe.method!, style: body),
              ],
              if (recipe.notes != null) ...<Widget>[
                SizedBox(height: context.fmSpace(16)),
                Text('Notes', style: _heading(colors)),
                const SizedBox(height: 4),
                Text(recipe.notes!, style: body),
              ],
              if (recipe.tags.isNotEmpty) ...<Widget>[
                SizedBox(height: context.fmSpace(16)),
                Text(recipe.tags.join(' · '), style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
              ],
              if (recipe.sourceUrl != null) ...<Widget>[
                SizedBox(height: context.fmSpace(8)),
                Text(recipe.sourceUrl!, style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
              ],
            ],
          ),
        ),
        Padding(
          padding: context.fmDense(const EdgeInsets.fromLTRB(16, 8, 16, 16)),
          child: Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  key: const Key('recipe-form-edit'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : () => setState(() => _preview = null),
                  child: const Text('Edit'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const Key('recipe-form-save'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Save recipe'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Asks for a block of pasted ingredient lines. Owns its text box so it is disposed with the dialog,
/// after the closing animation.
class _PasteDialog extends StatefulWidget {
  const _PasteDialog();

  @override
  State<_PasteDialog> createState() => _PasteDialogState();
}

class _PasteDialogState extends State<_PasteDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Paste ingredients'),
      content: TextField(
        key: const Key('recipe-form-paste-field'),
        controller: _text,
        autofocus: true,
        minLines: 5,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        decoration: const InputDecoration(hintText: '2 cups flour\n1 tsp salt\n3 eggs'),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('recipe-form-paste-confirm'),
          onPressed: () => Navigator.of(context).pop(_text.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

/// Asks for the name of a new category. Owns its text box, so the box is only disposed once the dialog
/// has finished closing.
class _NewCategoryDialog extends StatefulWidget {
  const _NewCategoryDialog();

  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  final TextEditingController _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New category'),
      content: TextField(
        key: const Key('recipe-form-category-name'),
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'e.g. Slow cooker'),
        onSubmitted: (String v) => Navigator.of(context).pop(v),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          key: const Key('recipe-form-category-add'),
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
