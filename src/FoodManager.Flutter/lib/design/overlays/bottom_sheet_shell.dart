// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `components/overlays/
// BottomSheet.{jsx,prompt.md}` (shared shell anatomy) cross-checked
// against every concrete sheet in `Food Manager.dc.html` (list actions,
// share, duplicate, edit) for the drag-to-dismiss/Done behavior the
// `.prompt.md` only summarizes ("draggable via the handle — release past
// 80px dismisses, spring-out easing on close"). Full extraction at
// `specs/008-design-system-component-library/extractions/
// ListActionsSheet.md` §6 (the motion this shell implements is shared by
// every sheet, not just List Actions). Read 2026-08-15.
//
// This is the **shared** shell every sheet in the design system composes
// (FR-006/cross-cutting requirement) — drag handle, drag-to-dismiss
// (handle-only, 80px release threshold, spring-out snap-back), and an
// optional trailing "Done" link. It intentionally does not know about any
// sheet's specific content.
//
// Translation decisions:
// - `showFmBottomSheet` wraps `showModalBottomSheet(enableDrag: false, ...)`
//   because Flutter's own built-in `enableDrag` lets the user drag from
//   *anywhere* on the sheet with its own threshold/curve; the prototype's
//   drag-to-dismiss is deliberately handle-only with an 80px release
//   threshold and a specific `cubic-bezier(.22,.9,.32,1)` snap-back, so
//   this shell implements that gesture itself on just the handle region
//   and disables the built-in one to avoid two competing drag recognizers.
// - `showFmBottomSheet` uses the framework's default modal-bottom-sheet
//   route transition rather than a custom `transitionAnimationController`:
//   an early version supplied its own controller to try to match the
//   prototype's `.28s` open/close duration exactly, but that fought with
//   `Navigator.pop`'s own route-disposal timing (observed as dismissal
//   sometimes not completing under test). The default transition is
//   Flutter's idiomatic modal-bottom-sheet motion (an `easeOut`-family
//   curve, ~250ms) — close to but not a literal port of the prototype's
//   `.28s cubic-bezier(.22,.9,.32,1)` — flagged as an approximation. The
//   drag-to-dismiss snap-back (the genuinely custom interaction, and the
//   one part of this motion with no Flutter built-in equivalent) *does*
//   use the prototype's exact curve via [FmMotion.sheetOpenCurve].
// - The prototype's two-stage close (280ms slide-out, then a separate
//   260ms `setTimeout` before unmounting) has no Flutter equivalent
//   needed: `ModalBottomSheetRoute`'s reverse transition already finishes
//   before the route is popped from the navigator, so there is nothing
//   extra to time.
// - `onDone` is optional (`null` renders no Done row) because not every
//   sheet in this design system wants the shell's fixed Done slot —
//   `FmListActionsSheet` manages its own per-panel header instead (see
//   its file header).
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// Presents [builder]'s content inside [FmBottomSheet]'s shared shell via
/// `showModalBottomSheet`, with drag disabled at the framework level (the
/// shell implements its own handle-only drag-to-dismiss instead — see the
/// file header).
Future<T?> showFmBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    enableDrag: false,
    builder: builder,
  );
}

/// The shared bottom-sheet shell: drag handle (drag-to-dismiss past
/// [dragDismissThreshold]), optional trailing "Done" link, and arbitrary
/// [child] content. See the file header for the full behavior trace.
class FmBottomSheet extends StatefulWidget {
  const FmBottomSheet({
    required this.child,
    this.onDone,
    this.doneLabel = 'Done',
    this.dragDismissThreshold = FmMotion.sheetDragDismissThreshold,
    super.key,
  });

  /// The sheet's content, below the handle (and below the Done row, if
  /// [onDone] is supplied).
  final Widget child;

  /// Tapped, the trailing "Done" link is shown. Left `null`, no Done row
  /// renders at all — the caller's [child] is responsible for its own
  /// header in that case (see `FmListActionsSheet`).
  final VoidCallback? onDone;

  final String doneLabel;

  /// Logical pixels the handle must be dragged down before release
  /// dismisses the sheet (`Navigator.maybePop`) rather than snapping back.
  final double dragDismissThreshold;

  @override
  State<FmBottomSheet> createState() => _FmBottomSheetState();
}

class _FmBottomSheetState extends State<FmBottomSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _snapBackController;
  Animation<double>? _snapBackAnimation;
  double _dragDy = 0;

  @override
  void initState() {
    super.initState();
    _snapBackController = AnimationController(
      vsync: this,
      duration: FmMotion.sheetOpen,
    );
  }

  @override
  void dispose() {
    _snapBackController.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails details) {
    _snapBackController.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragDy = (_dragDy + details.delta.dy).clamp(0.0, double.infinity);
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (_dragDy > widget.dragDismissThreshold) {
      Navigator.of(context).maybePop();
      return;
    }
    _snapBack();
  }

  void _onDragCancel() {
    setState(() => _dragDy = 0);
  }

  void _snapBack() {
    final double begin = _dragDy;
    if (begin == 0) {
      return;
    }
    final Animation<double> animation = Tween<double>(begin: begin, end: 0)
        .animate(CurvedAnimation(
      parent: _snapBackController,
      curve: FmMotion.sheetOpenCurve,
    ));
    _snapBackAnimation = animation;
    void listener() => setState(() => _dragDy = animation.value);
    animation.addListener(listener);
    _snapBackController
      ..value = 0
      ..forward().whenCompleteOrCancel(() {
        animation.removeListener(listener);
        if (_snapBackAnimation == animation) {
          _snapBackAnimation = null;
        }
      });
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Transform.translate(
        offset: Offset(0, _dragDy),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceCard,
            border: Border(top: BorderSide(color: colors.border)),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(FmRadius.sheet),
            ),
            boxShadow: FmShadow.sheet,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              GestureDetector(
                key: const Key('fm-bottom-sheet-handle'),
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: _onDragStart,
                onVerticalDragUpdate: _onDragUpdate,
                onVerticalDragEnd: _onDragEnd,
                onVerticalDragCancel: _onDragCancel,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 0, 4),
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.checkboxIdleBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.onDone != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: GestureDetector(
                      key: const Key('fm-bottom-sheet-done'),
                      onTap: widget.onDone,
                      child: Text(
                        widget.doneLabel,
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.green,
                        ),
                      ),
                    ),
                  ),
                ),
              Flexible(child: widget.child),
            ],
          ),
        ),
      ),
    );
  }
}
