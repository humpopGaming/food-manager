// Widgetbook use-cases for `FmCategoryRow` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/CategoriesPage.md`): unlocked/idle, locked
// (Uncategorised — distinct idle background, badge instead of grip, no
// gestures), lifted (dragging tint), a long name that ellipsis-truncates,
// double-tap-to-rename, and a live interactive swipe-to-delete demo (a
// real horizontal drag, since `FmCategoryRow` owns that gesture itself).
// Demo data mirrors the shopping-list screen's own example categories
// (Dairy, Bakery, Uncategorised).
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import 'category_row.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmCategoryRow',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Unlocked, idle',
      builder: (BuildContext context) => FmCategoryRow(
        index: 0,
        name: 'Dairy',
        onDoubleTap: () => debugPrint('rename Dairy'),
        onSwipeDelete: () => debugPrint('delete Dairy'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Locked (Uncategorised) — badge, no grip, no gestures',
      builder: (BuildContext context) => const FmCategoryRow(
        index: 0,
        name: 'Uncategorised',
        locked: true,
      ),
    ),
    WidgetbookUseCase(
      name: 'Lifted (mid-drag tint)',
      builder: (BuildContext context) => const FmCategoryRow(
        index: 0,
        name: 'Bakery',
        dragging: true,
      ),
    ),
    WidgetbookUseCase(
      name: 'Long name truncates with an ellipsis',
      builder: (BuildContext context) => const FmCategoryRow(
        index: 0,
        name: 'A genuinely enormous category name that would never fit on '
            'one line of a phone screen',
      ),
    ),
    WidgetbookUseCase(
      name: 'Double-tap to rename (watch the debug console)',
      builder: (BuildContext context) => FmCategoryRow(
        index: 0,
        name: 'Pantry',
        onDoubleTap: () => debugPrint('open rename sheet for Pantry'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Live swipe-to-delete (drag left past the threshold)',
      builder: (BuildContext context) => const _SwipeDemo(),
    ),
    WidgetbookUseCase(
      name: 'Live drag-to-reorder (press and hold the grip)',
      builder: (BuildContext context) => const _ReorderDemo(),
    ),
  ],
);

/// Standalone `FmCategoryRow` wired to a real `onSwipeDelete`, so the
/// gesture is exercisable live (FR-005c) rather than shown only as a
/// static state.
class _SwipeDemo extends StatefulWidget {
  const _SwipeDemo();

  @override
  State<_SwipeDemo> createState() => _SwipeDemoState();
}

class _SwipeDemoState extends State<_SwipeDemo> {
  bool _deleted = false;

  @override
  Widget build(BuildContext context) {
    if (_deleted) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('Deleted — reload the use-case to try again.'),
      );
    }
    return FmCategoryRow(
      index: 0,
      name: 'Frozen',
      onSwipeDelete: () => setState(() => _deleted = true),
    );
  }
}

/// A real `ReorderableListView` hosting several unlocked `FmCategoryRow`s
/// plus a trailing locked one, so the press-and-hold-to-drag reorder
/// mechanic (wired internally via `ReorderableDelayedDragStartListener`,
/// preserved unchanged from `lib/pages/category_management_page.dart` per
/// the extraction spec) is exercisable live, and the locked row's fixed
/// last position is visible.
class _ReorderDemo extends StatefulWidget {
  const _ReorderDemo();

  @override
  State<_ReorderDemo> createState() => _ReorderDemoState();
}

class _ReorderDemoState extends State<_ReorderDemo> {
  final List<String> _names = <String>['Dairy', 'Bakery', 'Pantry', 'Frozen'];
  int? _draggingIndex;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 5 * 56,
      child: ReorderableListView.builder(
        buildDefaultDragHandles: false,
        itemCount: _names.length + 1,
        onReorderStart: (int index) => setState(() => _draggingIndex = index),
        onReorderEnd: (_) => setState(() => _draggingIndex = null),
        onReorderItem: (int oldIndex, int newIndex) {
          if (oldIndex >= _names.length) {
            return;
          }
          setState(() {
            final String name = _names.removeAt(oldIndex);
            _names.insert(newIndex.clamp(0, _names.length), name);
          });
        },
        itemBuilder: (BuildContext context, int index) {
          final bool locked = index == _names.length;
          return KeyedSubtree(
            key: ValueKey<String>(locked ? 'Uncategorised' : _names[index]),
            child: FmCategoryRow(
              index: index,
              name: locked ? 'Uncategorised' : _names[index],
              locked: locked,
              dragging: _draggingIndex == index,
            ),
          );
        },
      ),
    );
  }
}
