import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/recipe.dart';
import '../models/shopping_list.dart';
import '../services/recipe_to_list_service.dart';

/// What the sheet did, for the page that opened it to tell the user.
class RecipeToListDone {
  const RecipeToListDone({required this.listName, required this.result});

  final String listName;
  final RecipeListResult result;
}

/// What to tell the user once something has been added to a list.
String listResultMessage(RecipeToListDone done) {
  final int added = done.result.added;
  final int updated = done.result.updated;
  final int already = done.result.alreadyThere;
  final String name = done.listName;
  String items(int n) => n == 1 ? '1 item' : '$n items';
  final String alreadyNote = already > 0 ? ' $already ${already == 1 ? 'was' : 'were'} already on it.' : '';

  if (added == 0 && updated == 0) return 'Everything was already on $name';
  final String head = added > 0 && updated > 0
      ? 'Added ${items(added)} to $name and updated $updated'
      : updated > 0
          ? 'Updated ${items(updated)} on $name'
          : 'Added ${items(added)} to $name';
  return already > 0 ? '$head.$alreadyNote' : head;
}

/// Opens "Add to shopping list" for [recipe] at [servings]. Null if closed without adding.
Future<RecipeToListDone?> showRecipeToListSheet(
  BuildContext context, {
  required RecipeToListService service,
  required Recipe recipe,
  required int servings,
}) {
  return _show(
    context,
    service: service,
    plan: (ShoppingList list) => service.plan(list, recipe, servings),
  );
}

/// Opens "Add to shopping list" for a whole plan: every ingredient of [meals] once, amounts added up, and
/// anything already on the list increased. Null if closed without adding.
Future<RecipeToListDone?> showPlanToListSheet(
  BuildContext context, {
  required RecipeToListService service,
  required List<PlannedMeal> meals,
}) {
  return _show(
    context,
    service: service,
    plan: (ShoppingList list) => service.planMany(list, meals),
  );
}

Future<RecipeToListDone?> _show(
  BuildContext context, {
  required RecipeToListService service,
  required List<RecipeListLine> Function(ShoppingList list) plan,
}) {
  return showFmBottomSheet<RecipeToListDone>(
    context,
    builder: (_) => _RecipeToListSheet(service: service, plan: plan),
  );
}

/// A checklist of the recipe's ingredients, all ticked, with the list they will go on. Ingredients already
/// on that list are shown but left off ("Already on your list"). The list is the one used last time; the
/// first time with several lists the user picks one, and it is easy to change here at any time.
class _RecipeToListSheet extends StatefulWidget {
  const _RecipeToListSheet({required this.service, required this.plan});

  final RecipeToListService service;
  final List<RecipeListLine> Function(ShoppingList list) plan;

  @override
  State<_RecipeToListSheet> createState() => _RecipeToListSheetState();
}

class _RecipeToListSheetState extends State<_RecipeToListSheet> {
  bool _loading = true;
  bool _choosing = false;
  bool _adding = false;
  bool _failed = false;
  List<ShoppingList> _lists = const <ShoppingList>[];
  ShoppingList? _list;
  List<RecipeListLine> _lines = const <RecipeListLine>[];
  final Set<int> _off = <int>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final RecipeListChoice choice = await widget.service.chooseList();
    if (!mounted) return;
    setState(() {
      _lists = choice.lists;
      _loading = false;
    });
    _useList(choice.chosen);
  }

  void _useList(ShoppingList? list) {
    setState(() {
      _list = list;
      _choosing = false;
      _off.clear();
      _lines = list == null ? const <RecipeListLine>[] : widget.plan(list);
    });
  }

  Future<void> _pick(ShoppingList list) async {
    await widget.service.rememberChoice(list.id);
    if (!mounted) return;
    // The list's Items are read again, since another list has other Items.
    final RecipeListChoice fresh = await widget.service.chooseList();
    if (!mounted) return;
    _lists = fresh.lists;
    _useList(fresh.lists.firstWhere((ShoppingList l) => l.id == list.id, orElse: () => list));
  }

  int get _count {
    int n = 0;
    for (int i = 0; i < _lines.length; i++) {
      if (!_lines[i].alreadyOnList && !_off.contains(i)) n++;
    }
    return n;
  }

  Future<void> _add() async {
    final ShoppingList? list = _list;
    if (list == null || _adding || _count == 0) return;
    setState(() {
      _adding = true;
      _failed = false;
    });
    final List<RecipeListLine> chosen = <RecipeListLine>[
      for (int i = 0; i < _lines.length; i++)
        if (!_off.contains(i)) _lines[i],
    ];
    final RecipeListResult result = await widget.service.add(list, chosen);
    if (!mounted) return;
    if (result.failed) {
      setState(() {
        _adding = false;
        _failed = true;
      });
      return;
    }
    Navigator.of(context).pop(RecipeToListDone(listName: list.name, result: result));
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final MediaQueryData media = MediaQuery.of(context);
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        // Material: the sheet shell paints a plain background, and list tiles need a Material to paint on.
        builder: (BuildContext context) => FmBottomSheet(
          child: Material(
            type: MaterialType.transparency,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (media.size.height - media.viewInsets.bottom) * 0.88),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: Text(
                      'Add to shopping list',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface),
                    ),
                  ),
                  if (_loading)
                    const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                  else if (_lists.isEmpty)
                    _message(colors, "You don't have a shopping list yet. Make one on the Lists tab, then come back.")
                  else ...<Widget>[
                    _listRow(colors),
                    if (_lines.any((RecipeListLine l) => l.updatesExisting))
                      Padding(
                        key: const Key('recipe-to-list-updates'),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          'Amounts already on your list will be updated.',
                          style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                        ),
                      ),
                    if (_list != null) Flexible(child: _checklist(colors)),
                    if (_list != null) _footer(colors),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(FmColorScheme colors, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurfaceVariant)),
      );

  Widget _listRow(FmColorScheme colors) {
    final ShoppingList? list = _list;
    if (list != null && !_choosing) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Adding to ${list.name}',
                key: const Key('recipe-list-name'),
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.onSurfaceVariant),
              ),
            ),
            if (_lists.length > 1)
              TextButton(
                key: const Key('recipe-list-change'),
                onPressed: _adding ? null : () => setState(() => _choosing = true),
                child: const Text('Change'),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            list == null ? 'Which list should recipes go to?' : 'Choose a list',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: colors.onSurfaceVariant),
          ),
        ),
        for (final ShoppingList option in _lists)
          ListTile(
            key: Key('recipe-list-option-${option.id}'),
            minVerticalPadding: 12,
            leading: Icon(
              option.id == list?.id ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: colors.primary,
            ),
            title: Text(option.name),
            subtitle: option.householdId != null ? const Text('Shared') : null,
            onTap: () => _pick(option),
          ),
        if (list == null) _message(colors, 'We will remember your choice. You can change it here any time.'),
      ],
    );
  }

  Widget _checklist(FmColorScheme colors) {
    return ListView.builder(
      shrinkWrap: true,
      itemCount: _lines.length,
      itemBuilder: (BuildContext context, int i) {
        final RecipeListLine line = _lines[i];
        final bool skipped = line.alreadyOnList;
        final bool on = !skipped && !_off.contains(i);
        return CheckboxListTile(
          key: Key('recipe-line-$i'),
          value: on,
          onChanged: skipped || _adding
              ? null
              : (bool? v) => setState(() {
                    if (v == true) {
                      _off.remove(i);
                    } else {
                      _off.add(i);
                    }
                  }),
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(line.name),
          subtitle: skipped
              ? const Text('Already on your list')
              : line.updatesExisting
                  ? Text('${line.amount == null ? '' : '${line.amount} · '}adds to what is on your list')
                  : (line.amount == null ? null : Text(line.amount!)),
        );
      },
    );
  }

  Widget _footer(FmColorScheme colors) {
    final int n = _count;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        border: Border(top: BorderSide(color: colors.surfaceContainer)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                key: const Key('recipe-to-list-failed'),
                "Couldn't add to your list, and nothing was changed. Please try again.",
                style: TextStyle(fontSize: 13, color: colors.red),
              ),
            ),
          FilledButton(
            key: const Key('recipe-add-confirm'),
            onPressed: n == 0 || _adding ? null : _add,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(
              _adding
                  ? 'Adding…'
                  : n == 0
                      ? 'Nothing to add'
                      : 'Add $n ${n == 1 ? 'item' : 'items'}',
            ),
          ),
        ],
      ),
    );
  }
}
