// Widgetbook use-cases for `FmListRow` (spec 008, FR-007). Only ever
// imported from `lib/widgetbook_main.dart` — the `widgetbook` package must
// never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec
// (`specs/008-design-system-component-library/extractions/ListsHome.md`):
// no badge, owner (received) badge, shared badge, "Empty" progress vs.
// "d/t items" progress, a long name that ellipsis-truncates, and a live
// drag-reorder demo (a real `ReorderableListView` of several rows, since
// `FmListRow` wires `ReorderableDelayedDragStartListener` internally).
// Demo data mirrors realistic list names an owner would actually have.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmListRow',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Private list, in progress (no badge)',
      builder: (BuildContext context) => const FmListRow(
        index: 0,
        name: 'Whole foods',
        itemCount: 8,
        checkedCount: 3,
      ),
    ),
    WidgetbookUseCase(
      name: 'Empty list (no badge)',
      builder: (BuildContext context) => const FmListRow(
        index: 0,
        name: 'Camping trip',
        itemCount: 0,
        checkedCount: 0,
      ),
    ),
    WidgetbookUseCase(
      name: 'Received from someone else (owner badge, non-interactive)',
      builder: (BuildContext context) => const FmListRow(
        index: 0,
        name: "Roommate's groceries",
        itemCount: 5,
        checkedCount: 1,
        badge: FmListRowBadge.ownedByOther,
      ),
    ),
    WidgetbookUseCase(
      name: 'Shared with others (shared badge, opens collaborators)',
      builder: (BuildContext context) => FmListRow(
        index: 0,
        name: 'Whole foods',
        itemCount: 8,
        checkedCount: 3,
        badge: FmListRowBadge.shared,
        onBadgeTap: () => debugPrint('open collaborators'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Long name truncates with an ellipsis',
      builder: (BuildContext context) => const FmListRow(
        index: 0,
        name: 'A shopping list with a genuinely enormous name that would '
            'never fit on one line of a phone screen',
        itemCount: 2,
        checkedCount: 0,
      ),
    ),
    WidgetbookUseCase(
      name: 'Tap vs. double-tap (open list vs. open list actions)',
      builder: (BuildContext context) => FmListRow(
        index: 0,
        name: 'Whole foods',
        itemCount: 8,
        checkedCount: 3,
        onTap: () => debugPrint('open list'),
        onDoubleTap: () => debugPrint('open list actions'),
      ),
    ),
    WidgetbookUseCase(
      name: 'Live drag-to-reorder (press and hold the grip)',
      builder: (BuildContext context) => const _ReorderDemo(),
    ),
  ],
);

/// A real `ReorderableListView` hosting several [FmListRow]s, so the
/// press-and-hold-to-drag reorder mechanic (wired internally via
/// `ReorderableDelayedDragStartListener`, preserved unchanged from
/// `lib/pages/lists_home_page.dart` per the extraction spec) is
/// exercisable live in the viewer, not just shown as a static state.
class _ReorderDemo extends StatefulWidget {
  const _ReorderDemo();

  @override
  State<_ReorderDemo> createState() => _ReorderDemoState();
}

class _ReorderDemoState extends State<_ReorderDemo> {
  final List<String> _names = <String>[
    'Whole foods',
    "Roommate's groceries",
    'Camping trip',
    'Party supplies',
  ];
  int? _draggingIndex;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 4 * 88,
      child: ReorderableListView.builder(
        buildDefaultDragHandles: false,
        itemCount: _names.length,
        onReorderStart: (int index) => setState(() => _draggingIndex = index),
        onReorderEnd: (_) => setState(() => _draggingIndex = null),
        onReorderItem: (int oldIndex, int newIndex) {
          setState(() {
            final String name = _names.removeAt(oldIndex);
            _names.insert(newIndex.clamp(0, _names.length), name);
          });
        },
        itemBuilder: (BuildContext context, int index) => Padding(
          key: ValueKey<String>(_names[index]),
          padding: const EdgeInsets.only(bottom: 10),
          child: FmListRow(
            index: index,
            name: _names[index],
            itemCount: 4,
            checkedCount: 1,
            dragging: _draggingIndex == index,
          ),
        ),
      ),
    );
  }
}
