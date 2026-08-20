// Throwaway preview entrypoint for eyeballing library components on-device
// before the real Widgetbook viewer (spec 008 User Story 2 / FR-006) exists.
// Not part of the production app — run directly:
//   flutter run -t lib/design/preview_main.dart
//
// Delete this file once the Widgetbook viewer lands; it is scaffolding for
// this checkpoint, not itself a spec deliverable — so the page-level state
// below (which a real ShoppingListPage/CategoryManagementPage owns) lives
// here rather than in `lib/design/`, and isn't unit-tested the way
// `lib/design/` widgets are (see list_row_test.dart/
// reorderable_row_list_test.dart for the tested behavior this orchestration
// exercises).
//
// Spec 010 (unify-list-row-component) update: this now drives `FmListRow`
// through the real `FmReorderableRowList` engine (not a hand-rolled drag
// state machine), exercising all four real row configurations — unchecked
// item, checked item, reorderable category, locked category — across two
// tabs, matching the shopping-list and category-management screens'
// respective row shapes.
library;

import 'package:flutter/material.dart';

import 'design.dart';

void main() {
  runApp(const _PreviewApp());
}

class _PreviewApp extends StatelessWidget {
  const _PreviewApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: FmColors.canvas,
      ),
      home: const _PreviewShell(),
    );
  }
}

class _PreviewShell extends StatefulWidget {
  const _PreviewShell();

  @override
  State<_PreviewShell> createState() => _PreviewShellState();
}

class _PreviewShellState extends State<_PreviewShell> {
  FmDensity _density = FmDensity.large;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: FmColors.canvas,
        appBar: AppBar(
          backgroundColor: FmColors.canvas,
          title: const Text(
            'FmListRow / FmReorderableRowList preview',
            style: TextStyle(color: FmColors.textPrimary),
          ),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Shopping items'),
              Tab(text: 'Categories'),
            ],
          ),
          actions: [
            PopupMenuButton<FmDensity>(
              initialValue: _density,
              onSelected: (d) => setState(() => _density = d),
              itemBuilder: (context) => FmDensity.values
                  .map((d) => PopupMenuItem(value: d, child: Text(d.name)))
                  .toList(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: Text(
                    'density: ${_density.name}',
                    style: const TextStyle(color: FmColors.textSecondary),
                  ),
                ),
              ),
            ),
          ],
        ),
        body: TabBarView(
          children: [
            _ItemsPreview(density: _density),
            _CategoriesPreview(density: _density),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 1: shopping-list-shaped rows — unchecked item (grip) and checked item
// (no grip, no drag) configurations, grouped under category headers exactly
// like ShoppingListPage's flat row list.
// ---------------------------------------------------------------------------

class _DemoItem {
  _DemoItem({required this.id, required this.name, required this.category, this.qty, this.note, this.checked = false});

  final int id;
  final String name;
  final String category;
  final String? qty;
  final String? note;
  bool checked;
}

sealed class _PreviewRow {
  const _PreviewRow();
}

class _PreviewHeaderRow extends _PreviewRow {
  const _PreviewHeaderRow(this.category);
  final String category;
}

class _PreviewItemRow extends _PreviewRow {
  const _PreviewItemRow(this.item);
  final _DemoItem item;
}

class _ItemsPreview extends StatefulWidget {
  const _ItemsPreview({required this.density});
  final FmDensity density;

  @override
  State<_ItemsPreview> createState() => _ItemsPreviewState();
}

class _ItemsPreviewState extends State<_ItemsPreview> {
  final List<_DemoItem> _items = [
    _DemoItem(id: 1, name: 'Whole milk', category: 'Dairy', qty: '2 L'),
    _DemoItem(id: 2, name: 'Free-range eggs', category: 'Dairy', qty: '12', note: 'Dozen'),
    _DemoItem(id: 3, name: 'Sourdough', category: 'Bakery'),
    _DemoItem(
      id: 4,
      name: 'Item with a very long name that will need to ellipsize',
      category: 'Bakery',
      checked: true,
    ),
  ];

  static const List<String> _order = ['Dairy', 'Bakery'];

  List<_PreviewRow> _buildRows() {
    final List<_PreviewRow> rows = [];
    for (final category in _order) {
      final List<_DemoItem> active = _items.where((i) => i.category == category && !i.checked).toList();
      if (active.isEmpty) continue;
      rows.add(_PreviewHeaderRow(category));
      for (final item in active) {
        rows.add(_PreviewItemRow(item));
      }
    }
    final List<_DemoItem> checked = _items.where((i) => i.checked).toList();
    if (checked.isNotEmpty) {
      rows.add(const _PreviewHeaderRow('Checked'));
      for (final item in checked) {
        rows.add(_PreviewItemRow(item));
      }
    }
    return rows;
  }

  void _handleReorder(List<_PreviewRow> rows, int oldIndex, int newIndex) {
    final _PreviewRow dragged = rows[oldIndex];
    if (dragged is! _PreviewItemRow) return;
    setState(() {
      _items.remove(dragged.item);
      // Simplified re-insertion for the demo: append at the end of its own
      // category. Full cross-category logic lives in ShoppingListPage.
      _items.add(dragged.item);
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<_PreviewRow> rows = _buildRows();
    return FmReorderableRowList(
      itemCount: rows.length,
      canDrag: (i) => rows[i] is _PreviewItemRow && !(rows[i] as _PreviewItemRow).item.checked,
      canDropAt: (i) => rows[i] is _PreviewItemRow || rows[i] is _PreviewHeaderRow,
      onReorder: (o, n) => _handleReorder(rows, o, n),
      itemBuilder: (context, index, drag) {
        final _PreviewRow row = rows[index];
        if (row is _PreviewHeaderRow) {
          return FmCategoryHeader(key: ValueKey('header-${row.category}'), label: row.category);
        }
        final _DemoItem item = (row as _PreviewItemRow).item;
        return FmListRow(
          key: ValueKey('item-${item.id}'),
          title: item.name,
          qty: item.qty,
          note: item.note,
          showCheckbox: true,
          checked: item.checked,
          trailing: item.checked ? FmRowTrailing.none : FmRowTrailing.grip,
          density: widget.density,
          onToggle: (v) => setState(() => item.checked = v),
          drag: drag,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Tab 2: category-management-shaped rows — reorderable categories (grip) and
// the locked "Uncategorised" row (padlock badge, never draggable, always
// last), matching CategoryManagementPage.
// ---------------------------------------------------------------------------

class _CategoriesPreview extends StatefulWidget {
  const _CategoriesPreview({required this.density});
  final FmDensity density;

  @override
  State<_CategoriesPreview> createState() => _CategoriesPreviewState();
}

class _CategoriesPreviewState extends State<_CategoriesPreview> {
  final List<String> _categories = ['Dairy', 'Bakery', 'Produce', 'Uncategorised'];

  bool _isLocked(String c) => c == 'Uncategorised';

  void _handleReorder(int oldIndex, int newIndex) {
    final String dragged = _categories[oldIndex];
    if (_isLocked(dragged)) return;
    setState(() {
      _categories.removeAt(oldIndex);
      final int lockedIndex = _categories.indexWhere(_isLocked);
      final int clamped = lockedIndex == -1 ? newIndex : newIndex.clamp(0, lockedIndex);
      _categories.insert(clamped, dragged);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FmReorderableRowList(
      itemCount: _categories.length,
      canDrag: (i) => !_isLocked(_categories[i]),
      onReorder: _handleReorder,
      itemBuilder: (context, index, drag) {
        final String category = _categories[index];
        final bool locked = _isLocked(category);
        return FmListRow(
          key: ValueKey('category-$category'),
          title: category,
          titleStyle: FmRowTitleStyle.category,
          trailing: locked ? FmRowTrailing.locked : FmRowTrailing.grip,
          density: widget.density,
          drag: drag,
        );
      },
    );
  }
}
