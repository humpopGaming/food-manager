// Throwaway preview entrypoint for eyeballing library components on-device
// before the real Widgetbook viewer (spec 008 User Story 2 / FR-006) exists.
// Not part of the production app — run directly:
//   flutter run -t lib/design/preview_main.dart
//
// Delete this file once the Widgetbook viewer lands; it is scaffolding for
// this checkpoint, not itself a spec deliverable — so the drag/reorder
// orchestration below (which page-level state a real ShoppingListPage
// would eventually own) lives here rather than in `lib/design/`, and isn't
// unit-tested the way `lib/design/` widgets are (see item_row_test.dart
// for the tested drag *behavior* this orchestration exercises).
//
// This demonstrates same-category drag-to-reorder + categorized grouping,
// ported from `Food Manager.dc.html`'s `rowDown`/`rowMove`/`rowUp`/
// `_reorderWithinCat` and `groups`/`enrich()` — see item_row.dart's header
// for the full translation notes. Simplifications made only for this demo
// harness (not library behavior):
// - Checked items stay inline in their category (not moved to the
//   prototype's separate collapsed "checked items" section, which is a
//   distinct, unimplemented feature).
// - A category's header always shows if it has any items, checked
//   included (the prototype hides a group with zero *active* items).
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
      home: const _CategorizedListPreviewPage(),
    );
  }
}

class _DemoItem {
  _DemoItem({
    required this.id,
    required this.name,
    required this.category,
    this.qty,
    this.note,
    this.checked = false,
  });

  final int id;
  final String name;
  final String category;
  final String? qty;
  final String? note;
  bool checked;

  _DemoItem copyWith({bool? checked}) => _DemoItem(
        id: id,
        name: name,
        category: category,
        qty: qty,
        note: note,
        checked: checked ?? this.checked,
      );
}

class _DragState {
  const _DragState({
    required this.itemId,
    required this.category,
    required this.startIndex,
    required this.rowH,
    required this.targetIndex,
    required this.dy,
  });

  final int itemId;
  final String category;
  final int startIndex;
  final double rowH;
  final int targetIndex;
  final double dy;

  _DragState copyWith({int? targetIndex, double? dy}) => _DragState(
        itemId: itemId,
        category: category,
        startIndex: startIndex,
        rowH: rowH,
        targetIndex: targetIndex ?? this.targetIndex,
        dy: dy ?? this.dy,
      );
}

const List<String> _categoryOrder = ['Dairy', 'Bakery', 'Uncategorised'];

class _CategorizedListPreviewPage extends StatefulWidget {
  const _CategorizedListPreviewPage();

  @override
  State<_CategorizedListPreviewPage> createState() =>
      _CategorizedListPreviewPageState();
}

class _CategorizedListPreviewPageState
    extends State<_CategorizedListPreviewPage> {
  FmDensity _density = FmDensity.large;
  _DragState? _drag;
  final Map<int, GlobalKey> _rowKeys = {};

  List<_DemoItem> _items = [
    _DemoItem(id: 1, name: 'Whole milk', category: 'Dairy', qty: '2 L'),
    _DemoItem(
      id: 2,
      name: 'Free-range eggs',
      category: 'Dairy',
      qty: '12',
      note: 'Dozen',
    ),
    _DemoItem(id: 3, name: 'Sourdough', category: 'Bakery'),
    _DemoItem(
      id: 4,
      name: 'Item with a very long name that will need to ellipsize',
      category: 'Uncategorised',
    ),
  ];

  GlobalKey _keyFor(int itemId) =>
      _rowKeys.putIfAbsent(itemId, () => GlobalKey());

  void _toggle(_DemoItem item, bool checked) {
    setState(() {
      _items = [
        for (final i in _items)
          if (i.id == item.id) i.copyWith(checked: checked) else i,
      ];
    });
  }

  void _dragStart(_DemoItem item, int startIndex, LongPressStartDetails _) {
    final RenderBox box =
        _keyFor(item.id).currentContext!.findRenderObject()! as RenderBox;
    setState(() {
      _drag = _DragState(
        itemId: item.id,
        category: item.category,
        startIndex: startIndex,
        targetIndex: startIndex,
        rowH: box.size.height,
        dy: 0,
      );
    });
  }

  void _dragUpdate(int activeCount, LongPressMoveUpdateDetails details) {
    final _DragState? drag = _drag;
    if (drag == null) return;
    final double dy = details.localOffsetFromOrigin.dy;
    int target = drag.startIndex + (dy / drag.rowH).round();
    target = target.clamp(0, activeCount - 1);
    setState(() => _drag = drag.copyWith(targetIndex: target, dy: dy));
  }

  void _dragEnd(LongPressEndDetails _) {
    final _DragState? drag = _drag;
    if (drag == null) return;
    setState(() {
      if (drag.targetIndex != drag.startIndex) {
        _items = _reorderWithinCategory(
          _items,
          drag.category,
          drag.startIndex,
          drag.targetIndex,
        );
      }
      _drag = null;
    });
  }

  void _dragCancel() => setState(() => _drag = null);

  static List<_DemoItem> _reorderWithinCategory(
    List<_DemoItem> items,
    String category,
    int from,
    int to,
  ) {
    final List<int> positions = [
      for (var i = 0; i < items.length; i++)
        if (items[i].category == category && !items[i].checked) i,
    ];
    if (from < 0 || from >= positions.length) return items;
    final List<_DemoItem> active = [for (final p in positions) items[p]];
    final _DemoItem moved = active.removeAt(from);
    active.insert(to, moved);
    final List<_DemoItem> out = List.of(items);
    for (var k = 0; k < positions.length; k++) {
      out[positions[k]] = active[k];
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: FmColors.canvas,
      appBar: AppBar(
        backgroundColor: FmColors.canvas,
        title: const Text(
          'Categorized drag-to-reorder preview',
          style: TextStyle(color: FmColors.textPrimary),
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
      body: ListView(children: _buildGroups()),
    );
  }

  List<Widget> _buildGroups() {
    final List<Widget> widgets = [];
    for (final category in _categoryOrder) {
      final List<_DemoItem> categoryItems =
          _items.where((i) => i.category == category).toList();
      if (categoryItems.isEmpty) continue;

      widgets.add(FmCategoryHeader(label: category));

      final int activeCount = categoryItems.where((i) => !i.checked).length;
      var activeIdx = 0;
      for (final item in categoryItems) {
        final bool isActive = !item.checked;
        final int? idxInCat = isActive ? activeIdx : null;
        if (isActive) activeIdx++;

        final bool lifted = _drag != null && _drag!.itemId == item.id;
        final bool reorderActiveForCat =
            _drag != null && _drag!.category == category;
        double displacement = 0;
        if (reorderActiveForCat && !lifted && idxInCat != null) {
          final _DragState d = _drag!;
          if (d.targetIndex > d.startIndex &&
              idxInCat > d.startIndex &&
              idxInCat <= d.targetIndex) {
            displacement = -d.rowH;
          } else if (d.targetIndex < d.startIndex &&
              idxInCat >= d.targetIndex &&
              idxInCat < d.startIndex) {
            displacement = d.rowH;
          }
        }

        widgets.add(
          FmListRow(
            key: _keyFor(item.id),
            title: item.name,
            qty: item.qty,
            note: item.note,
            showCheckbox: true,
            checked: item.checked,
            trailing: item.checked ? FmRowTrailing.none : FmRowTrailing.grip,
            density: _density,
            onToggle: (v) => _toggle(item, v),
            drag: FmRowDrag(
              lifted: lifted,
              liftDy: lifted ? _drag!.dy : 0,
              reorderActive: reorderActiveForCat,
              displacement: displacement,
              onDragStart:
                  isActive ? (d) => _dragStart(item, idxInCat!, d) : null,
              onDragUpdate:
                  isActive ? (d) => _dragUpdate(activeCount, d) : null,
              onDragEnd: isActive ? _dragEnd : null,
              onDragCancel: isActive ? _dragCancel : null,
            ),
          ),
        );
      }
    }
    return widgets;
  }
}
