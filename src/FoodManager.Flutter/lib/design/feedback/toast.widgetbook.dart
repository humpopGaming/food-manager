// Widgetbook use-cases for `FmToast`/`FmToastHost` (spec 008, FR-007). Only
// ever imported from `lib/widgetbook_main.dart` — the `widgetbook` package
// must never leak into the production entrypoint (SC-004).
//
// Covers, per the extraction spec (`specs/008-design-system-component-
// library/extractions/ToastNotifications.md`), all three real kinds
// (`undo`/`info`/`added` — no `error` kind, see §0) with realistic copy
// from the prototype's own trigger inventory (§5): `'"Sourdough" removed'`
// (item-delete undo), `'Left "Roommate's groceries"'` (leave-list info),
// `'Sorted into Bakery'` (AI-categorization added). Each use-case is a
// button that fires the toast live (FR-005c) via a real `FmToastController`
// /`FmToastHost` pair, so auto-dismiss timing, the undo tap, and the
// countdown bar are all exercisable on-device, not shown as static states
// only. Both themes via the global `ThemeAddon`.
library;

import 'package:flutter/material.dart';
import 'package:widgetbook/widgetbook.dart';

import '../design.dart';

final WidgetbookComponent useCases = WidgetbookComponent(
  name: 'FmToast',
  useCases: <WidgetbookUseCase>[
    WidgetbookUseCase(
      name: 'Undo (item deleted)',
      builder: (BuildContext context) => _ToastDemo(
        buttonLabel: 'Delete "Sourdough"',
        onFire: (FmToastController controller) => controller.show(
          FmToastSpec.undo(
            text: '"Sourdough" removed',
            onUndo: () {},
          ),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Info (list left, no action)',
      builder: (BuildContext context) => _ToastDemo(
        buttonLabel: 'Leave "Roommate\'s groceries"',
        onFire: (FmToastController controller) => controller.show(
          const FmToastSpec.info('Left "Roommate\'s groceries"'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Added (AI categorization)',
      builder: (BuildContext context) => _ToastDemo(
        buttonLabel: 'Add "Sourdough"',
        onFire: (FmToastController controller) => controller.show(
          const FmToastSpec.added('Sorted into Bakery'),
        ),
      ),
    ),
    WidgetbookUseCase(
      name: 'Long message + action (overflow check)',
      builder: (BuildContext context) => _ToastDemo(
        buttonLabel: 'Delete long-named item',
        onFire: (FmToastController controller) => controller.show(
          FmToastSpec.undo(
            text:
                '"Extra virgin cold-pressed organic olive oil, 1 litre bottle" removed',
            onUndo: () {},
          ),
        ),
      ),
    ),
  ],
);

/// A button that fires a toast on a real [FmToastController]/[FmToastHost]
/// pair, positioned the way a real page would (bottom of the screen,
/// dropped straight into a `Column` — see `toast.dart`'s header on the
/// inline, non-overlay presentation pattern).
class _ToastDemo extends StatefulWidget {
  const _ToastDemo({required this.buttonLabel, required this.onFire});

  final String buttonLabel;
  final void Function(FmToastController controller) onFire;

  @override
  State<_ToastDemo> createState() => _ToastDemoState();
}

class _ToastDemoState extends State<_ToastDemo> {
  final FmToastController _controller = FmToastController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: ElevatedButton(
                onPressed: () => widget.onFire(_controller),
                child: Text(widget.buttonLabel, textAlign: TextAlign.center),
              ),
            ),
          ),
          FmToastHost(controller: _controller),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
