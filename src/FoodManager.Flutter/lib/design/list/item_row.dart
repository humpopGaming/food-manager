// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), read 2026-08-09. Ground truth
// used, in order: `Food Manager.dc.html` (the live app's actual item-row
// rendering, incl. its `ITEM_SIZES` map, `rowDown`/`rowMove`/`rowUp`/
// `rowCancel` drag engine, and `fgStyle`/`boxStyle`/`nameStyle`/`qtyStyle`/
// `noteStyle`/`gripStyle` builders) over `components/lists/ItemRow.
// {prompt.md,jsx,d.ts}` (a static, simplified extraction that disagrees
// with the live app in a few places — see below) — per the spec's
// conflict rule, the prototype wins.
//
// Translation decisions:
// - `checked`/`name`/`note`/`qty`/`size`/`onToggle` is `ItemRow.d.ts`'s
//   full public contract; `lifted` is added on top of it here because the
//   owner explicitly asked for drag-to-reorder, sourced from
//   `Food Manager.dc.html`'s real drag engine rather than the static
//   `ItemRow.jsx` (which disclaims drag as "omitted ... as this is a
//   static recreation"). `locked` is still NOT included: it's a
//   `CategoryRow`-level concept (the `Uncategorised` category), not an
//   item state — no item-level locked treatment exists anywhere in
//   `Food Manager.dc.html`.
// - The prototype's reorder is scoped to the SAME category the drag
//   started in (`rowDown`/`_reorderWithinCat` filter items by
//   `item.category === p.category`) — there is no cross-category
//   drag-and-drop anywhere in the drag engine (confirmed: no
//   `overCat`/`dropTarget`/`targetCategory`/etc., and `item.category` is
//   never reassigned during a drag). Category changes only ever happen
//   via AI categorization on add. This widget matches that: dragging only
//   reorders among the siblings the caller passes as `reorderActive`/
//   `displacement` for, it never changes `checked`/category itself.
// - `rowH` (used for the target-index math) is measured once, from the
//   dragged row's own rendered height, and reused uniformly for every
//   sibling's displacement — this is the *prototype's own* approximation
//   (`reorder.rowH` is captured once at press time), not something
//   invented here; it only truly holds when rows in a category are a
//   uniform height, same limitation the source has.
// - Checkbox and drag-grip are NOT separate design-system components in
//   this project (no `Checkbox.prompt.md` / `DragGrip.prompt.md` exist —
//   contrast the retired `13df384c...` project, which did have them).
//   `Food Manager.dc.html` and `ItemRow.jsx` both inline them directly
//   into the row, so they're private widgets here rather than
//   independently exported library components.
// - Per-density `checkIconSize`/`gripSize`/`nameSize`/`qtySize`/`noteSize`
//   come from `Food Manager.dc.html`'s `ITEM_SIZES`, not `ItemRow.jsx`'s
//   `SIZES` map: the latter derives checkmark size as `box - 6` and fixes
//   qty at 12px for every density, but the live app uses distinct,
//   non-derived numbers for both (see `tokens/spacing.dart`).
// - The live app expands the checkbox's tap target via CSS padding +
//   negative margin (~box+20px, still under 48dp at every density). Per
//   the spec's Android touch-target edge case, this widget instead
//   guarantees a true `FmSpacing.tapTargetMinAndroid` (48dp) hit area via
//   `OverflowBox`, regardless of visual checkbox size.
// - The prototype excludes the checkbox from starting a drag via a
//   `data-zone="checkbox"` DOM check (`zone !== 'checkbox'` in
//   `rowDown`). Ported as a structural split instead: the long-press
//   gesture only wraps the name/qty/note/grip region, as a sibling of the
//   checkbox rather than an ancestor, so there's no gesture-arena
//   ambiguity between "tap to check" and "long-press to drag".
// - The drag grip is hidden entirely once `checked` (`showGrip: !c`), and
//   dragging is disabled too (`!item.collected` gate in `rowDown`) —
//   ported as-is: `onDragStart` etc. are never wired when `checked`.
// - Post-drop "settling": the prototype forces `transition: none` for one
//   frame after a drop (`itemSettling`) so the just-reordered array
//   doesn't visibly animate from its old displaced position. Flutter's
//   declarative rebuild doesn't have the same reflow-flash risk — the
//   idle (non-`reorderActive`) branch already always uses `Duration.zero`
//   here (nothing else moves a row while idle in this port, since swipe
//   isn't implemented), so the same "no jarring snap" outcome holds
//   without needing to port the two-frame trick itself.
// - Strikethrough uses the prototype's exact decoration (green
//   underline-through, 2px thick), not the browser default black/inherit
//   line `ItemRow.jsx` would render.
//
// 2026-08-15 additions (`ShoppingListScreen.md`, closing gaps flagged in
// `ItemRow.md`'s "Summary for the owner"):
// - `struck` (`item.strike`): an independent-of-`checked` boolean per
//   `ItemRow.md` §2 — name renders `colors.textStruck` (`#8b95a1`, neither
//   full `textPrimary` nor the checked-muted `textMuted`) with the same
//   strikethrough decoration. `checked` still wins when both are true
//   (matches the shipped page's pre-existing `_itemLabels` precedence,
//   which this widget now replaces).
// - `onNameTap`/`onNameDoubleTap`: the row body's single/double-tap
//   disambiguation is still the *caller's* responsibility (the shipped
//   page already has a working 260ms debounce timer implementing this,
//   `ItemRow.md` §3's ~300ms single/double-tap window at the page level,
//   ported before this design-system piece existed) — this widget only
//   exposes the callbacks and attaches them to the name/note region so
//   the page's existing debounce logic can keep driving them unchanged.
// - `wrapGrip`: the shipped app's drag-reorder is a working
//   `ReorderableListView` + `ReorderableDelayedDragStartListener` on the
//   grip (press-and-hold lift, settle animation) — NOT the
//   `onDragStart`/`onDragUpdate`/`onDragEnd` manual long-press model this
//   file originally speculated for a not-yet-built drag system. Per this
//   piece's explicit instruction to preserve the shipped drag mechanic
//   exactly rather than rebuild it, `wrapGrip` lets the caller substitute
//   its own listener (e.g. `ReorderableDelayedDragStartListener`) around
//   the visual grip, so the page can keep its real drag mechanism while
//   still using this widget's grip visuals. `onDragStart`/`onDragUpdate`/
//   `onDragEnd`/`onDragCancel` are left in place for callers (e.g.
//   Widgetbook demos) that do want the manual long-press model.
library;

import 'package:flutter/widgets.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The shopping-list item row: checkbox, name, tabular qty, optional note,
/// drag grip. Left border shows green when unchecked/active.
class FmItemRow extends StatelessWidget {
  const FmItemRow({
    required this.name,
    this.qty,
    this.note,
    this.checked = false,
    this.struck = false,
    this.density = FmDensity.large,
    this.onToggle,
    this.onNameTap,
    this.onNameDoubleTap,
    this.lifted = false,
    this.liftDy = 0,
    this.reorderActive = false,
    this.displacement = 0,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onDragCancel,
    this.wrapGrip,
    super.key,
  });

  final String name;

  /// Combined quantity + unit, e.g. "2 L" — rendered in JetBrains Mono,
  /// tabular figures.
  final String? qty;
  final String? note;
  final bool checked;

  /// `item.strike` (`ItemRow.md` §2) — independent of [checked]; see this
  /// file's header for the precedence rule when both are true.
  final bool struck;

  /// Matches Settings > List item size.
  final FmDensity density;
  final ValueChanged<bool>? onToggle;

  /// Single tap on the name/note/qty region (not the checkbox or grip).
  /// See this file's header — the caller drives its own single/double-tap
  /// debounce timing.
  final VoidCallback? onNameTap;

  /// Double tap on the name/note/qty region — opens the edit sheet.
  final VoidCallback? onNameDoubleTap;

  /// True only for the one row currently being long-press-dragged.
  final bool lifted;

  /// Live vertical drag delta while [lifted] (`reorder.dy`).
  final double liftDy;

  /// True while any sibling this row shares a category with is being
  /// dragged (this row included) — selects the displacement transition.
  final bool reorderActive;

  /// Vertical shift to make room for the dragged row (`±rowH`, 0 when not
  /// displaced). Ignored while [lifted].
  final double displacement;

  /// Fires ~300ms into a press outside the checkbox zone, if the row
  /// isn't [checked]. `null` (together with the other drag callbacks)
  /// disables dragging for this row.
  final GestureLongPressStartCallback? onDragStart;
  final GestureLongPressMoveUpdateCallback? onDragUpdate;
  final GestureLongPressEndCallback? onDragEnd;
  final VoidCallback? onDragCancel;

  /// Wraps the visual grip widget (e.g. with a
  /// `ReorderableDelayedDragStartListener`) so a caller can drive its own
  /// drag mechanism through this row's grip visuals. See this file's
  /// header. Defaults to the identity function.
  final Widget Function(Widget grip)? wrapGrip;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final FmItemRowDensityValues sz = FmSpacing.itemRow[density]!;
    final bool draggable = !checked &&
        (onDragStart != null || onDragUpdate != null || onDragEnd != null);
    final bool nameGestures = onNameTap != null || onNameDoubleTap != null;

    final Color background = lifted ? colors.border : colors.canvas;
    final Color leftBorderColor = lifted
        ? colors.green
        : (checked ? const Color(0x00000000) : colors.green);
    final double translateY =
        lifted ? liftDy : (reorderActive ? displacement : 0);
    final double scale = lifted ? 1.03 : 1.0;
    final Duration duration = lifted
        ? Duration.zero
        : (reorderActive ? FmMotion.displace : Duration.zero);

    final Widget textAndGrip = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      name,
                      style: FmTypography.itemName(density).copyWith(
                        color: checked
                            ? colors.textMuted
                            : (struck ? colors.textStruck : colors.textPrimary),
                        decoration: (checked || struck)
                            ? TextDecoration.lineThrough
                            : TextDecoration.none,
                        decorationColor: colors.green,
                        decorationThickness: 2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (qty != null && qty!.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      qty!,
                      style: FmTypography.qty(density).copyWith(
                        color: checked ? colors.textFaint : colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
              if (note != null && note!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    note!,
                    style: FmTypography.itemNote(density).copyWith(
                      color:
                          checked ? colors.noteCheckedDim : colors.textMuted,
                      decoration: (checked || struck)
                          ? TextDecoration.lineThrough
                          : TextDecoration.none,
                      decorationColor: colors.green,
                      decorationThickness: 2,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (!checked) ...[
          SizedBox(width: sz.gap + FmSpacing.gripLeadingInset),
          (wrapGrip ?? (Widget grip) => grip)(
            ItemRowDragGrip(size: sz.gripSize, active: lifted, colors: colors),
          ),
        ],
      ],
    );

    return AnimatedContainer(
      duration: duration,
      curve: FmMotion.displaceCurve,
      transformAlignment: Alignment.center,
      transform: Matrix4.identity()
        ..translateByDouble(0.0, translateY, 0.0, 1.0)
        ..scaleByDouble(scale, scale, scale, 1),
      decoration: BoxDecoration(
        color: background,
        border: Border(
          left: BorderSide(color: leftBorderColor, width: FmBorderWidth.active),
          bottom: BorderSide(
            color: colors.borderSubtle,
            width: FmBorderWidth.divider,
          ),
        ),
        boxShadow: lifted ? FmShadow.rowLifted : null,
      ),
      padding: EdgeInsets.fromLTRB(
        FmSpacing.rowPadXLeft,
        sz.rowPadY,
        FmSpacing.rowPadXRight,
        sz.rowPadY,
      ),
      child: Row(
        children: [
          _Checkbox(
            checked: checked,
            boxSize: sz.checkboxSize,
            iconSize: sz.checkIconSize,
            onChanged: onToggle,
            colors: colors,
          ),
          SizedBox(width: sz.gap),
          Expanded(
            child: (draggable || nameGestures)
                ? GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPressStart: draggable ? onDragStart : null,
                    onLongPressMoveUpdate: draggable ? onDragUpdate : null,
                    onLongPressEnd: draggable ? onDragEnd : null,
                    onLongPressCancel: draggable ? onDragCancel : null,
                    onTap: onNameTap,
                    onDoubleTap: onNameDoubleTap,
                    child: textAndGrip,
                  )
                : textAndGrip,
          ),
        ],
      ),
    );
  }
}

class _Checkbox extends StatelessWidget {
  const _Checkbox({
    required this.checked,
    required this.boxSize,
    required this.iconSize,
    required this.colors,
    this.onChanged,
  });

  final bool checked;
  final double boxSize;
  final double iconSize;
  final FmColorScheme colors;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final Widget visual = DecoratedBox(
      decoration: BoxDecoration(
        color: checked ? colors.green : const Color(0x00000000),
        border: Border.all(
          color: checked ? colors.green : colors.checkboxIdleBorder,
          width: FmBorderWidth.checkbox,
        ),
      ),
      child: SizedBox(
        width: boxSize,
        height: boxSize,
        child: checked
            ? Center(
                child: SizedBox(
                  width: iconSize,
                  height: iconSize,
                  child: CustomPaint(
                    painter: _CheckmarkPainter(
                      renderedSize: iconSize,
                      color: colors.checkGlyph,
                    ),
                  ),
                ),
              )
            : null,
      ),
    );

    return SizedBox(
      width: boxSize,
      height: boxSize,
      child: OverflowBox(
        minWidth: FmSpacing.tapTargetMinAndroid,
        minHeight: FmSpacing.tapTargetMinAndroid,
        maxWidth: FmSpacing.tapTargetMinAndroid,
        maxHeight: FmSpacing.tapTargetMinAndroid,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onChanged == null ? null : () => onChanged!(!checked),
          child: Center(child: visual),
        ),
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter({required this.renderedSize, required this.color});

  final double renderedSize;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = FmBorderWidth.checkGlyphStrokeAt24 * renderedSize / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Path "M20 6L9 17l-5-5" from a 24x24 viewBox, as fractions of size.
    final Path path = Path()
      ..moveTo(size.width * (20 / 24), size.height * (6 / 24))
      ..lineTo(size.width * (9 / 24), size.height * (17 / 24))
      ..lineTo(size.width * (5 / 24), size.height * (12 / 24));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CheckmarkPainter oldDelegate) =>
      oldDelegate.renderedSize != renderedSize ||
      oldDelegate.color != color;
}

/// Not exported from `design.dart` — this isn't an independent design
/// component (see the file header), just named instead of underscore
/// -private so widget tests can assert on it directly.
class ItemRowDragGrip extends StatelessWidget {
  const ItemRowDragGrip({
    required this.size,
    required this.colors,
    this.active = false,
    super.key,
  });

  final double size;
  final FmColorScheme colors;

  /// Tints green while the row is lifted (`gripStyle.color` in the
  /// prototype).
  final bool active;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SixDotPainter(active: active, colors: colors),
      ),
    );
  }
}

class _SixDotPainter extends CustomPainter {
  const _SixDotPainter({required this.active, required this.colors});

  final bool active;
  final FmColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = active ? colors.green : colors.textDisabled
      ..style = PaintingStyle.fill;
    // circle cx/cy 9,15 x 6,12,18 in a 24x24 viewBox; r=1.6.
    final double r = size.shortestSide * (1.6 / 24);
    final List<double> xs = [size.width * (9 / 24), size.width * (15 / 24)];
    final List<double> ys = [
      size.height * (6 / 24),
      size.height * (12 / 24),
      size.height * (18 / 24),
    ];
    for (final double y in ys) {
      for (final double x in xs) {
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SixDotPainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.colors != colors;
}
