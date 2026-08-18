// Widgetbook use-cases for `FmItemRow` and `FmCategoryHeader` (spec 008,
// FR-007). Only ever imported from `lib/widgetbook_main.dart` — the
// `widgetbook` package must never leak into the production entrypoint
// (SC-004).
//
// These are the two oldest components in this library — built before
// Widgetbook existed in this project, exercised only via the throwaway
// `lib/design/preview_main.dart` on-device harness. This file is what
// finally lets `preview_main.dart` be retired (spec 008's explicit
// instruction: "Retire lib/design/preview_main.dart once Widgetbook covers
// what it did"): it covers every individual state per `ItemRow.md`/
// `ShoppingListScreen.md` (unchecked/checked/struck, density, long-name
// ellipsis) AND ports `preview_main.dart`'s live categorized
// drag-to-reorder demo verbatim (same `_DragState`/`_reorderWithinCategory`
// same-category-only logic — see `item_row.dart`'s header for why this is
// the correct, already-shipped mechanic, not something to rebuild), so
// nothing preview_main.dart demonstrated stops being demonstrable.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmItemRow',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Unchecked, with quantity and note',
      builder: (BuildContext context) => const FmItemRow(
        name: 'Whole milk',
        qty: '2 L',
        note: 'Not 2%',
      ),
    ),
    WidgetbookUseCase(
      name: 'Checked (strikethrough, dimmed, grip hidden)',
      builder: (BuildContext context) => const FmItemRow(
        name: 'Free-range eggs',
        qty: '12',
        note: 'Dozen',
        checked: true,
      ),
    ),
    WidgetbookUseCase(
      name: 'Struck (independent of checked — ItemRow.md §2)',
      builder: (BuildContext context) => const FmItemRow(
        name: 'Sourdough',
        struck: true,
      ),
    ),
    WidgetbookUseCase(
      name: 'Long name ellipsizes',
      builder: (BuildContext context) => const FmItemRow(
        name: 'Item with a very long name that will need to ellipsize '
            'on any realistic phone width',
        qty: '3',
      ),
    ),
    WidgetbookUseCase(
      name: 'Density: small / medium / large',
      builder: (BuildContext context) => const _DensityDemo(),
    ),
    WidgetbookUseCase(
      name: 'Live categorized drag-to-reorder (press and hold the grip)',
      builder: (BuildContext context) => const _CategorizedReorderDemo(),
    ),
  ],
);

class _DensityDemo extends StatefulWidget {
  const _DensityDemo();

  @override
  State<_DensityDemo> createState() => _DensityDemoState();
}

class _DensityDemoState extends State<_DensityDemo> {
  FmDensity _density = FmDensity.large;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: SegmentedButton<FmDensity>(
            segments: FmDensity.values
                .map((FmDensity d) =>
                    ButtonSegment<FmDensity>(value: d, label: Text(d.name)))
                .toList(),
            selected: <FmDensity>{_density},
            onSelectionChanged: (Set<FmDensity> s) =>
                setState(() => _density = s.first),
          ),
        ),
        FmItemRow(name: 'Whole milk', qty: '2 L', density: _density),
      ],
    );
  }
}

/// Ports `preview_main.dart`'s categorized drag-to-reorder demo verbatim
/// (same drag math, same same-category-only reorder), so retiring that
/// throwaway entrypoint loses no coverage. See this file's header.
class _CategorizedReorderDemo extends StatefulWidget {
  const _CategorizedReorderDemo();

  @override
  State<_CategorizedReorderDemo> createState() =>
      _CategorizedReorderDemoState();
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

const List<String> _categoryOrder = <String>['Dairy', 'Bakery', 'Uncategorised'];

class _CategorizedReorderDemoState extends State<_CategorizedReorderDemo> {
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};
  _DragState? _drag;

  List<_DemoItem> _items = <_DemoItem>[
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
      _rowKeys.putIfAbsent(itemId, GlobalKey.new);

  void _toggle(_DemoItem item, bool checked) {
    setState(() {
      _items = <_DemoItem>[
        for (final _DemoItem i in _items)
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
    final List<int> positions = <int>[
      for (int i = 0; i < items.length; i++)
        if (items[i].category == category && !items[i].checked) i,
    ];
    if (from < 0 || from >= positions.length) return items;
    final List<_DemoItem> active = <_DemoItem>[
      for (final int p in positions) items[p],
    ];
    final _DemoItem moved = active.removeAt(from);
    active.insert(to, moved);
    final List<_DemoItem> out = List<_DemoItem>.of(items);
    for (int k = 0; k < positions.length; k++) {
      out[positions[k]] = active[k];
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: _buildGroups());
  }

  List<Widget> _buildGroups() {
    final List<Widget> widgets = <Widget>[];
    for (final String category in _categoryOrder) {
      final List<_DemoItem> categoryItems =
          _items.where((_DemoItem i) => i.category == category).toList();
      if (categoryItems.isEmpty) continue;

      widgets.add(FmCategoryHeader(label: category));

      final int activeCount =
          categoryItems.where((_DemoItem i) => !i.checked).length;
      int activeIdx = 0;
      for (final _DemoItem item in categoryItems) {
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
          FmItemRow(
            key: _keyFor(item.id),
            name: item.name,
            qty: item.qty,
            note: item.note,
            checked: item.checked,
            onToggle: (bool v) => _toggle(item, v),
            lifted: lifted,
            liftDy: lifted ? _drag!.dy : 0,
            reorderActive: reorderActiveForCat,
            displacement: displacement,
            onDragStart:
                isActive ? (LongPressStartDetails d) => _dragStart(item, idxInCat!, d) : null,
            onDragUpdate: isActive
                ? (LongPressMoveUpdateDetails d) => _dragUpdate(activeCount, d)
                : null,
            onDragEnd: isActive ? _dragEnd : null,
            onDragCancel: isActive ? _dragCancel : null,
          ),
        );
      }
    }
    return widgets;
  }
}
