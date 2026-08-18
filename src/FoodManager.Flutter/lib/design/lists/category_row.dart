// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// "CATEGORIES PAGE" block (lines ~189-217) and its `catDown`/`catMove`/
// `catUp`/`catCancel`/`deleteCat` handlers plus the `categoriesView`
// render-model builder (lines ~1274-1397, ~1922-1955), read 2026-08-15.
// Full extraction at `specs/008-design-system-component-library/
// extractions/CategoriesPage.md`. `components/lists/CategoryRow.jsx`
// (mirrored locally) was also read for anatomy cross-check — its locked
// badge agrees with the prototype, but its name-label styling (not
// uppercase, 15px/w600, no tracking) disagrees and is stale; the
// prototype's own `nameStyle` (uppercase, 700, 1.2px tracking) wins per
// the spec's conflict rule, matching what `lib/pages/
// category_management_page.dart`'s pre-existing row already did.
//
// Translation decisions (see the extraction spec for the full trace):
// - Drag-to-reorder is intentionally NOT implemented here: the owner's
//   explicit instruction is that `lib/pages/category_management_page.dart`'s
//   existing `ReorderableListView.builder(buildDefaultDragHandles: false,
//   ...)` + `proxyDecorator` (press-and-hold lift, settle animation, scale
//   + shadow while lifted) stays unchanged. `FmCategoryRow` only wraps its
//   own grip in `ReorderableDelayedDragStartListener` (same shape as
//   `FmListRow`) so a caller's existing `ReorderableListView.builder` gets
//   the mechanism for free; it takes a plain `dragging` bool for the
//   background/border-color tint, no dy/scale/shadow of its own (adding a
//   second shadow would double the page's own proxy decorator's).
// - Swipe-to-delete IS new implementation here (not a preserved mechanic):
//   the pre-existing page used a stock `Dismissible` as a stand-in, which
//   doesn't match the prototype's tuned `[-170, 0]`-clamped,
//   `-95`-threshold, 190ms-`ease`-then-mutate swipe. This widget owns that
//   gesture directly via `onHorizontalDrag*`, separate from the grip's own
//   long-press-drag zone (no gesture-arena conflict, same "zones don't
//   overlap" shape `FmItemRow`'s checkbox/name split already uses).
// - Locked rows never start any gesture (matching `catDown`/`catUp`'s own
//   `if (cat.locked) return` guards): no swipe, no double-tap, no drag —
//   `onDoubleTap`/`onSwipeDelete` are simply never wired when [locked].
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';
import '../list/item_row.dart' show ItemRowDragGrip;

/// One row of the Categories-management screen: uppercase name, a locked
/// badge (for the always-present "Uncategorised" category) OR a drag grip,
/// swipe-left-to-delete, and double-tap-to-rename. See
/// `specs/008-design-system-component-library/extractions/
/// CategoriesPage.md` for the full anatomy/behavior extraction this
/// implements.
///
/// Designed to be used as the `itemBuilder` content of a
/// `ReorderableListView.builder(buildDefaultDragHandles: false, ...)` —
/// [index] wires the internal drag-handle listener to that list's existing
/// reorder mechanism, which is preserved unchanged (see the file header).
class FmCategoryRow extends StatefulWidget {
  const FmCategoryRow({
    required this.index,
    required this.name,
    this.locked = false,
    this.dragging = false,
    this.density = FmDensity.large,
    this.onDoubleTap,
    this.onSwipeDelete,
    super.key,
  });

  /// This row's index in the backing list — wires
  /// `ReorderableDelayedDragStartListener`, nothing else. Ignored when
  /// [locked] (locked rows render no grip).
  final int index;

  final String name;

  /// True only for the always-present "Uncategorised" category — no grip,
  /// no double-tap, no swipe, a distinct idle background, and a "LOCKED"
  /// badge in place of the grip.
  final bool locked;

  /// True only for the one row currently being long-press-dragged
  /// (`lifted` in the prototype) — tints the background/left-border/grip,
  /// nothing else (scale/shadow live in the caller's own `proxyDecorator`,
  /// see the file header).
  final bool dragging;

  /// Matches Settings > List item size (same density lever `FmItemRow`
  /// uses — both read the prototype's single `ITEM_SIZES` map).
  final FmDensity density;

  /// Fires when two taps land on this row within Flutter's own
  /// double-tap window (`kDoubleTapTimeout`, 300ms — matches the
  /// prototype's own hand-timed window exactly). `null`/ignored when
  /// [locked]. There is no single-tap callback: a lone tap does nothing in
  /// the prototype (confirmed in the extraction spec §3).
  final VoidCallback? onDoubleTap;

  /// Fires once the swipe-left-to-delete exit animation (190ms) finishes,
  /// mirroring the prototype's own animate-then-mutate order. `null`
  /// disables the swipe gesture entirely (and it's never wired when
  /// [locked]).
  final VoidCallback? onSwipeDelete;

  @override
  State<FmCategoryRow> createState() => _FmCategoryRowState();
}

class _FmCategoryRowState extends State<FmCategoryRow> {
  double _dx = 0;
  bool _isPanning = false;
  bool _exiting = false;

  bool get _swipeEnabled => !widget.locked && widget.onSwipeDelete != null;

  void _onDragStart(DragStartDetails details) {
    if (_exiting) {
      return;
    }
    setState(() => _isPanning = true);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_exiting) {
      return;
    }
    double next = _dx + details.delta.dx;
    if (next > 0) {
      next = 0;
    }
    if (next < -FmSpacing.categorySwipeMaxDx) {
      next = -FmSpacing.categorySwipeMaxDx;
    }
    setState(() => _dx = next);
  }

  Future<void> _onDragEnd(DragEndDetails details) async {
    if (_exiting) {
      return;
    }
    if (_dx < -FmSpacing.categorySwipeDeleteThreshold) {
      setState(() {
        _isPanning = false;
        _exiting = true;
        _dx = -FmSpacing.categorySwipeExitDx;
      });
      await Future<void>.delayed(FmMotion.categorySwipe);
      if (!mounted) {
        return;
      }
      widget.onSwipeDelete?.call();
      return;
    }
    setState(() {
      _isPanning = false;
      _dx = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final FmItemRowDensityValues sz = FmSpacing.itemRow[widget.density]!;

    final Color leftBorderColor = widget.locked ? colors.border : colors.green;
    final Color background = widget.dragging
        ? colors.border
        : (widget.locked ? colors.canvasAlt : colors.canvas);

    final Widget fg = Container(
      key: const Key('fm-category-row-fg'),
      padding: EdgeInsets.fromLTRB(
        FmSpacing.rowPadXLeft,
        sz.rowPadY,
        FmSpacing.rowPadXRight,
        sz.rowPadY,
      ),
      decoration: BoxDecoration(
        color: background,
        border: Border(
          left: BorderSide(color: leftBorderColor, width: FmBorderWidth.active),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              widget.name.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FmTypography.categoryName(widget.density).copyWith(
                color: widget.locked ? colors.textFaint : colors.textHi,
              ),
            ),
          ),
          SizedBox(width: sz.gap),
          if (widget.locked)
            _LockedBadge(key: const Key('fm-category-row-locked-badge'), colors: colors)
          else
            ReorderableDelayedDragStartListener(
              key: const Key('fm-category-row-grip'),
              index: widget.index,
              child: SizedBox(
                width: FmSpacing.tapTargetMinAndroid,
                height: FmSpacing.tapTargetMinAndroid,
                child: Center(
                  child: ItemRowDragGrip(
                    size: sz.gripSize,
                    active: widget.dragging,
                    colors: colors,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final Widget content = AnimatedContainer(
      duration: _isPanning ? Duration.zero : FmMotion.categorySwipe,
      curve: FmMotion.categorySwipeCurve,
      transformAlignment: Alignment.center,
      transform: Matrix4.translationValues(_dx, 0, 0),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: widget.dragging
                ? const Color(0x00000000)
                : colors.borderSubtle,
            width: FmBorderWidth.divider,
          ),
        ),
      ),
      child: fg,
    );

    return Stack(
      children: <Widget>[
        if (_swipeEnabled)
          Positioned.fill(
            child: IgnorePointer(
              child: Opacity(
                opacity: _dx < 0 ? 1 : 0,
                child: Container(
                  key: const Key('fm-category-row-delete-reveal'),
                  color: colors.red,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CustomPaint(painter: _TrashPainter(color: colors.checkGlyph)),
                  ),
                ),
              ),
            ),
          ),
        if (_swipeEnabled)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: _onDragStart,
            onHorizontalDragUpdate: _onDragUpdate,
            onHorizontalDragEnd: (DragEndDetails d) => _onDragEnd(d),
            onDoubleTap: widget.onDoubleTap,
            child: content,
          )
        else
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: widget.locked ? null : widget.onDoubleTap,
            child: content,
          ),
      ],
    );
  }
}

class _LockedBadge extends StatelessWidget {
  const _LockedBadge({required this.colors, super.key});

  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceLocked,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 12,
            height: 12,
            child: CustomPaint(painter: _PadlockPainter(color: colors.textFaint)),
          ),
          const SizedBox(width: 5),
          Text(
            'LOCKED',
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: colors.textFaint,
            ),
          ),
        ],
      ),
    );
  }
}

/// `M4 11h16v10a1.5 1.5 0 0 1-1.5 1.5h-13A1.5 1.5 0 0 1 4 21z` shackle-plus
/// -body padlock outline, `stroke-width:2`.
class _PadlockPainter extends CustomPainter {
  const _PadlockPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;

    final Rect body = Rect.fromLTWH(4 * s, 11 * s, 16 * s, 10 * s);
    canvas.drawRRect(RRect.fromRectAndRadius(body, Radius.circular(1.5 * s)), paint);

    final Rect shackleRect = Rect.fromLTWH(8 * s, -1 * s, 8 * s, 12 * s);
    canvas.drawArc(shackleRect, 3.14159, 3.14159, false, paint);
  }

  @override
  bool shouldRepaint(_PadlockPainter oldDelegate) => oldDelegate.color != color;
}

/// `M3 6h18 M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2 M19 6l-1 14a2 2 0 0 1-2
/// 2H8a2 2 0 0 1-2-2L5 6`, 24x24 viewBox, `stroke-width:1.9` — same trash
/// glyph used for item-row delete reveals elsewhere in the prototype.
class _TrashPainter extends CustomPainter {
  const _TrashPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    double x(double v) => size.width * (v / 24);
    double y(double v) => size.height * (v / 24);

    canvas.drawLine(Offset(x(3), y(6)), Offset(x(21), y(6)), paint);
    canvas.drawPath(
      Path()
        ..moveTo(x(8), y(6))
        ..lineTo(x(8), y(4))
        ..cubicTo(x(8), y(2.9), x(8.9), y(2), x(10), y(2))
        ..lineTo(x(14), y(2))
        ..cubicTo(x(15.1), y(2), x(16), y(2.9), x(16), y(4))
        ..lineTo(x(16), y(6)),
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(x(19), y(6))
        ..lineTo(x(18), y(20))
        ..cubicTo(x(18), y(21.1), x(17.1), y(22), x(16), y(22))
        ..lineTo(x(8), y(22))
        ..cubicTo(x(6.9), y(22), x(6), y(21.1), x(6), y(20))
        ..lineTo(x(5), y(6)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TrashPainter oldDelegate) => oldDelegate.color != color;
}
