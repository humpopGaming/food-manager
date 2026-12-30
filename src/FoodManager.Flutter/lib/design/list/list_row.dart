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
//   guarantees a true `FmSpacing.tapTargetMinAndroid` (48dp) hit area by
//   reserving a real 48dp layout footprint with the visual glyph centred
//   inside it (an earlier `OverflowBox`-based version painted 48dp without
//   it being hit-testable — `RenderBox.hitTest` bounds itself to a
//   widget's own reported size before ever calling `hitTestChildren`,
//   fixed during spec 010).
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
// App redesign (Stitch, spec 014 round 2) addition:
// - `cardStyle` is an opt-in flag (default false), not a blanket restyle.
//   Only `ShoppingListPage` passes `cardStyle: true`, getting Stitch's
//   rounded, bordered, shadowed, gapped card look instead (see
//   `tokens/shape.dart`'s `FmRadius.card`/`FmShadow.card` for the values
//   and their own note on why this deviates from `DESIGN.md`'s flat,
//   shadow-less item-row spec for this Stitch-sourced track).
//   `CategoryManagementPage` (spec 010) no longer composes `FmListRow` at
//   all as of STITCH-HANDOVER.md §9/§10 — it was rebuilt against
//   `manage-categories.html` with its own bespoke row (icon badge + item
//   count + drag grip), since Stitch's category row shape doesn't fit this
//   component's checkbox-centric contract. It still reuses this file's
//   `FmRowDragGrip`/`FmRowLockedBadge`.
//
// Spec 010 (unify-list-row-component) additions:
// - `FmListRow` (renamed here from `FmItemRow`) deliberately merges the
//   design project's separate `lists/ItemRow` and `lists/CategoryRow`
//   entries into one component. FR-010 of spec 010 mandates exactly one
//   row component for every row on both the shopping-list and
//   category-management screens (including the checked/purchased
//   section) — keeping two components (one per screen) would leave the
//   feature's own problem unsolved. `trailing`/`titleStyle`/`showCheckbox`
//   are the orthogonal switches that let one row express both shapes.
// - `struck` is a separate prop from `checked`: it is the shopping list's
//   single-tap strike-through, an app-level item state with no
//   counterpart anywhere in `ItemRow.d.ts`'s public contract (that
//   contract only has `checked`). Recorded here rather than silently
//   folded into `checked` because the two are visually and semantically
//   independent (an item can be struck without being purchased).
library;


import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter/widgets.dart';

import '../feedback/hold_radiate.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';
import 'reorderable_row_list.dart' show FmRowDrag;

/// Selects which typography/casing a row's title uses.
enum FmRowTitleStyle {
  /// `FmTypography.itemName(density)` — shopping-list rows.
  item,

  /// `FmTypography.categoryRowName(density)` + uppercased text (in Dart,
  /// matching `FmCategoryHeader`'s existing precedent) — category rows.
  category,
}

/// What occupies the row's trailing slot.
enum FmRowTrailing {
  /// `FmRowDragGrip` — the row is reorderable.
  grip,

  /// `FmRowLockedBadge` — the row can never be reordered or deleted.
  locked,

  /// Nothing — e.g. a checked/purchased shopping-list row.
  none,
}

/// The single shared row for both the shopping-list and
/// category-management screens (spec 010-unify-list-row-component,
/// FR-010). Supersedes the separate `FmItemRow`/`CategoryRow` split —
/// see this file's header for why.
class FmListRow extends StatelessWidget {
  const FmListRow({
    required this.title,
    this.titleStyle = FmRowTitleStyle.item,
    this.qty,
    this.note,
    this.showCheckbox = false,
    this.checked = false,
    this.struck = false,
    this.trailing = FmRowTrailing.none,
    this.density = FmDensity.large,
    this.onToggle,
    this.onTitleTap,
    this.onTitleHold,
    this.drag = FmRowDrag.disabled,
    this.cardStyle = false,
    super.key,
  });

  final String title;
  final FmRowTitleStyle titleStyle;

  /// Combined quantity + unit, e.g. "2 L" — rendered in JetBrains Mono,
  /// tabular figures.
  final String? qty;
  final String? note;
  final bool showCheckbox;

  /// Purchased: dims + strikes + hides the grip + blocks drag, regardless
  /// of [trailing]/[drag] (L-5).
  final bool checked;

  /// Single-tap strike-through, independent of [checked] (L-6) — an
  /// app-level item state with no counterpart in `ItemRow.d.ts` (see this
  /// file's header).
  final bool struck;

  final FmRowTrailing trailing;

  /// Matches Settings > List item size.
  final FmDensity density;
  final ValueChanged<bool>? onToggle;
  final VoidCallback? onTitleTap;

  /// Run after the user holds still on the title (a ring grows from the finger until it fires).
  /// Holding then MOVING is a drag-to-reorder instead (see [drag]).
  final VoidCallback? onTitleHold;

  /// Drag visuals + gesture callbacks supplied by `FmReorderableRowList`.
  /// [FmRowDrag.disabled] for rows that never participate.
  final FmRowDrag drag;

  /// App redesign (Stitch, spec 014 round 2) opt-in — see this file's
  /// header. Rounded corners + subtle border/shadow + a gap below instead
  /// of the left accent stripe + bottom divider.
  final bool cardStyle;

  @override
  Widget build(BuildContext context) {
    final FmItemRowDensityValues sz = FmSpacing.itemRow[density]!;
    final bool showGrip = trailing == FmRowTrailing.grip && !checked;
    final bool draggable = showGrip &&
        (drag.onDragStart != null ||
            drag.onDragUpdate != null ||
            drag.onDragEnd != null);
    final bool hasTitleTap = onTitleTap != null || onTitleHold != null;

    // Real Stitch markup (`shopping-list.html`'s checked `<article>`): a
    // checked/struck card swaps its whole background from
    // `surface-container-lowest` to a dimmer `surface-container-low/70`
    // and drops to `opacity-85` — the card visually recedes, not just its
    // title text growing a strikethrough (found 2026-09-17 design QA: this
    // widget previously only ever used `surfaceCard`, regardless of
    // `checked`/`struck`).
    final bool dimmed = cardStyle && (checked || struck);
    final Color background = drag.lifted
        ? context.fmColors.border
        : (cardStyle
            ? (dimmed ? context.fmColors.surfaceContainerLow : context.fmColors.surfaceCard)
            : context.fmColors.canvas);
    // Locked rows (the "Uncategorised" category) keep a dim, non-active
    // left-border accent — distinct from both the green "active/draggable"
    // and transparent "checked" states — matching the pre-unification
    // category page's `locked ? AppColors.textFaintest : AppColors.primary`
    // left stripe (regression found in review round 2: this branch was
    // missing, so locked rows silently got the same green accent as active
    // rows).
    final Color leftBorderColor = drag.lifted
        ? context.fmColors.green
        : (trailing == FmRowTrailing.locked
            ? context.fmColors.textFaint
            : (checked ? const Color(0x00000000) : context.fmColors.green));
    final double translateY =
        drag.lifted ? drag.liftDy : (drag.reorderActive ? drag.displacement : 0);
    final double scale = drag.lifted ? FmDrag.liftScale : 1.0;
    final Duration duration = drag.lifted
        ? Duration.zero
        : (drag.reorderActive ? FmMotion.displace : Duration.zero);

    final TextStyle titleTextStyle = titleStyle == FmRowTitleStyle.category
        ? FmTypography.categoryRowName(density)
        : FmTypography.itemName(density);
    final String displayTitle =
        titleStyle == FmRowTitleStyle.category ? title.toUpperCase() : title;

    Widget trailingWidget = const SizedBox.shrink();
    if (showGrip) {
      trailingWidget = FmRowDragGrip(size: sz.gripSize, active: drag.lifted);
    } else if (trailing == FmRowTrailing.locked) {
      trailingWidget = const FmRowLockedBadge();
    }

    // Accessible label for the title region: the display title plus any
    // state a sighted user infers visually (strike-through styling, the
    // locked badge) that a screen-reader user would otherwise miss since
    // this Column's own text semantics are replaced below (excludeSemantics)
    // to avoid duplicate announcements alongside the custom label/actions.
    final String titleSemanticsLabel = <String>[
      displayTitle,
      if (checked || struck) 'struck through',
      if (trailing == FmRowTrailing.locked) 'locked',
    ].join(', ');

    final Widget titleColumn = Semantics(
      label: titleSemanticsLabel,
      button: hasTitleTap,
      onTap: onTitleTap,
      // Flutter's Semantics/SemanticsAction has no native "press and hold"
      // action — this is exposed as a custom action so TalkBack/VoiceOver
      // users can reach rename/edit from the accessibility actions menu
      // instead of only via the raw hold gesture.
      customSemanticsActions: onTitleHold != null
          ? <CustomSemanticsAction, VoidCallback>{
              const CustomSemanticsAction(label: 'Rename'): onTitleHold!,
            }
          : null,
      excludeSemantics: true,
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
                  displayTitle,
                  style: titleTextStyle.copyWith(
                    color: checked ? context.fmColors.textMuted : context.fmColors.textPrimary,
                    decoration: (checked || struck)
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                    decorationColor: context.fmColors.green,
                    decorationThickness: 2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (qty != null && qty!.isNotEmpty) ...[
                const SizedBox(width: 8),
                // STITCH-HANDOVER.md §2.4: a colored pill badge next to the
                // name, not plain trailing text — muted when checked.
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: checked ? context.fmColors.surfaceContainer : context.fmColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    qty!,
                    // A struck/checked row previously only struck the
                    // title — the qty chip's own text kept no decoration
                    // at all, so "Bread · Qty 1" visibly left "Qty 1"
                    // un-struck (found 2026-09-18). Same mechanism as the
                    // title just above.
                    style: FmTypography.qty(density).copyWith(
                      color: checked ? context.fmColors.onSurfaceVariant : context.fmColors.primary,
                      decoration: (checked || struck) ? TextDecoration.lineThrough : TextDecoration.none,
                      decorationColor: context.fmColors.green,
                      decorationThickness: 2,
                    ),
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
                // Same fix as the qty chip above — the note previously
                // kept no decoration at all on a struck/checked row.
                style: FmTypography.itemNote(density).copyWith(
                  color:
                      checked ? context.fmColors.noteCheckedDim : context.fmColors.textMuted,
                  decoration: (checked || struck) ? TextDecoration.lineThrough : TextDecoration.none,
                  decorationColor: context.fmColors.green,
                  decorationThickness: 2,
                ),
              ),
            ),
        ],
      ),
    );

    final Widget titleAndTrailing = Row(
      children: [
        Expanded(child: titleColumn),
        if (trailing != FmRowTrailing.none && (showGrip || trailing == FmRowTrailing.locked)) ...[
          SizedBox(width: sz.gap + FmSpacing.gripLeadingInset),
          trailingWidget,
        ],
      ],
    );

    // The long-press drag detector and the title tap detectors live in the
    // SAME subtree, as a sibling of the checkbox (never an ancestor), so
    // there is no gesture-arena ambiguity between "tap to check" and
    // "long-press to drag" (L-10, L-12).
    Widget titleRegionFor(FmRowHoldState hold) => (draggable || hasTitleTap)
        ? FmRowTapRegion(
            hold: hold,
            deferDrag: onTitleHold != null,
            // `titleColumn` already carries an explicit `Semantics` node
            // describing this region's label/button/tap/custom-actions —
            // without this, GestureDetector's own default (unlabeled)
            // auto-semantics node surfaces as a duplicate, unlabeled stop
            // ahead of it for any row with onTitleTap/onTitleDoubleTap set
            // (found in review round 2, verified via debugDumpSemanticsTree).
            excludeFromSemantics: true,
            onTap: onTitleTap,
            onLongPressStart: draggable ? drag.onDragStart : null,
            onLongPressMoveUpdate: draggable ? drag.onDragUpdate : null,
            onLongPressEnd: draggable ? drag.onDragEnd : null,
            onLongPressCancel: draggable ? drag.onDragCancel : null,
            child: titleAndTrailing,
          )
        : titleAndTrailing;

    final BoxDecoration decoration = cardStyle
        ? BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(FmRadius.card),
            border: Border.all(color: context.fmColors.borderSubtle),
            boxShadow: drag.lifted ? FmShadow.rowLifted : FmShadow.card,
          )
        : BoxDecoration(
            color: background,
            border: Border(
              left: BorderSide(color: leftBorderColor, width: FmBorderWidth.active),
              bottom: BorderSide(
                color: context.fmColors.borderSubtle,
                width: FmBorderWidth.divider,
              ),
            ),
            boxShadow: drag.lifted ? FmShadow.rowLifted : null,
          );

    final Widget card = AnimatedContainer(
      duration: duration,
      curve: FmMotion.displaceCurve,
      transformAlignment: Alignment.center,
      // Real Stitch markup insets every row 16px from the screen edge —
      // the same gutter the progress bar/filter chips/category headers
      // already use — via the shared `px-margin-mobile` on their common
      // container, not a per-card margin. This widget has no such shared
      // ancestor padding, so the inset is added directly here (found
      // 2026-09-17 design QA: cards previously ran edge-to-edge).
      margin: cardStyle ? EdgeInsets.fromLTRB(16, 0, 16, sz.rowGap) : EdgeInsets.zero,
      transform: Matrix4.identity()
        ..translateByDouble(0.0, translateY, 0.0, 1.0)
        ..scaleByDouble(scale, scale, scale, 1),
      decoration: decoration,
      child: FmRowHoldHost(
        enabled: onTitleHold != null,
        onHold: onTitleHold,
        borderRadius: cardStyle ? BorderRadius.circular(FmRadius.card) : BorderRadius.zero,
        // A press on the checkbox is a check, never the start of an edit.
        shouldStart: (Offset local) =>
            !showCheckbox || local.dx > FmSpacing.rowPadXLeft + sz.checkboxSize + sz.gap,
        builder: (BuildContext context, FmRowHoldState hold) => Padding(
          // The padding lives inside the ring so the ring fills the whole card.
          padding: EdgeInsets.fromLTRB(
            FmSpacing.rowPadXLeft,
            sz.rowPadY,
            FmSpacing.rowPadXRight,
            sz.rowPadY,
          ),
          child: Row(
            children: [
              if (showCheckbox) ...[
                Semantics(
                  label: checked
                      ? 'Mark $title as unchecked'
                      : 'Mark $title as checked',
                  button: true,
                  checked: checked,
                  onTap: onToggle == null ? null : () => onToggle!(!checked),
                  excludeSemantics: true,
                  child: _Checkbox(
                    checked: checked,
                    boxSize: sz.checkboxSize,
                    iconSize: sz.checkIconSize,
                    onChanged: onToggle,
                  ),
                ),
                SizedBox(width: sz.gap),
              ],
              Expanded(child: titleRegionFor(hold)),
            ],
          ),
        ),
      ),
    );

    // Drag tilt (`FmDrag.maxTiltDegrees`): ALWAYS wrapped, never
    // conditionally on `drag.lifted` — only the *value* passed to `turns`
    // varies (0 for every non-lifted row, live for the lifted one).
    // Conditionally wrapping only while lifted would change this build's
    // widget *type* at this tree position the instant a drag starts,
    // which — per this row's own long-press `GestureDetector` living
    // inside `card`'s subtree, below this wrapper — unmounts and remounts
    // that element (and its active long-press recognizer) mid-gesture,
    // silently dropping every subsequent `onLongPressMoveUpdate`/
    // `onLongPressEnd` for that pointer. This is the exact same class of
    // bug `reorderable_row_list.dart`'s own header comment documents for
    // its `Opacity` wrapper one layer up — found the same way, via this
    // change's own reorder widget-test regressions (drag start fired,
    // `moveBy` silently no-op'd, drop landed the item back at its origin).
    final Widget tilted = AnimatedRotation(
      turns: drag.lifted ? drag.tiltDegrees / 360 : 0,
      duration: FmDrag.tiltDuration,
      curve: FmDrag.tiltCurve,
      child: card,
    );

    // Stitch's `opacity-85` on the whole checked/struck `<article>` — the
    // dimmed background alone (above) reads as a mere color swap; the
    // opacity is what actually sells "pushed into the background".
    return dimmed ? Opacity(opacity: 0.85, child: tilted) : tilted;
  }
}

/// Shared between the hold ring (which owns "the edit already fired") and the title region (which
/// must not lift the row for a drag once it has).
class FmRowHoldState {
  bool fired = false;
}

/// Wraps the card's content in the radiating hold ring and hands the title region the shared
/// [FmRowHoldState]. A stateful widget so the state object survives rebuilds mid-press.
class FmRowHoldHost extends StatefulWidget {
  const FmRowHoldHost({
    required this.enabled,
    required this.onHold,
    required this.borderRadius,
    required this.shouldStart,
    required this.builder,
  });

  final bool enabled;
  final VoidCallback? onHold;
  final BorderRadius borderRadius;
  final bool Function(Offset local) shouldStart;
  final Widget Function(BuildContext context, FmRowHoldState hold) builder;

  @override
  State<FmRowHoldHost> createState() => _FmRowHoldHostState();
}

class _FmRowHoldHostState extends State<FmRowHoldHost> {
  final FmRowHoldState _hold = FmRowHoldState();

  @override
  Widget build(BuildContext context) {
    return FmHoldRadiate(
      enabled: widget.enabled,
      borderRadius: widget.borderRadius,
      shouldStart: widget.shouldStart,
      onStarted: () => _hold.fired = false,
      onTriggered: () {
        _hold.fired = true;
        widget.onHold?.call();
      },
      child: widget.builder(context, _hold),
    );
  }
}

/// The title's tap and long-press detector.
///
/// A tap fires at once (there is no double-tap any more, so nothing to wait for). A long-press
/// drives drag-to-reorder, but only once the finger MOVES: holding still is the edit gesture,
/// handled by the ring around the card ([FmHoldRadiate]). [deferDrag] is false for a row with no
/// hold action, which keeps the old behaviour of lifting the instant the long-press is recognised.
class FmRowTapRegion extends StatefulWidget {
  const FmRowTapRegion({
    required this.child,
    required this.excludeFromSemantics,
    required this.hold,
    required this.deferDrag,
    this.onTap,
    this.onLongPressStart,
    this.onLongPressMoveUpdate,
    this.onLongPressEnd,
    this.onLongPressCancel,
  });

  final Widget child;
  final bool excludeFromSemantics;
  final FmRowHoldState hold;
  final bool deferDrag;
  final VoidCallback? onTap;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureLongPressMoveUpdateCallback? onLongPressMoveUpdate;
  final GestureLongPressEndCallback? onLongPressEnd;
  final GestureLongPressCancelCallback? onLongPressCancel;

  @override
  State<FmRowTapRegion> createState() => _FmRowTapRegionState();
}

class _FmRowTapRegionState extends State<FmRowTapRegion> {
  LongPressStartDetails? _pendingStart;
  bool _dragging = false;

  void _reset() {
    _pendingStart = null;
    _dragging = false;
  }

  void _startDrag(LongPressStartDetails d) {
    _dragging = true;
    widget.onLongPressStart?.call(d);
  }

  void _handleLongPressStart(LongPressStartDetails d) {
    if (widget.hold.fired) return;
    if (widget.deferDrag) {
      _pendingStart = d;
    } else {
      _startDrag(d);
    }
  }

  void _handleLongPressMove(LongPressMoveUpdateDetails d) {
    if (!_dragging) {
      final LongPressStartDetails? pending = _pendingStart;
      if (pending == null || widget.hold.fired) return;
      if (d.localOffsetFromOrigin.distance <= FmHoldRadiate.cancelSlop) return;
      _startDrag(pending);
    }
    widget.onLongPressMoveUpdate?.call(d);
  }

  void _handleLongPressEnd(LongPressEndDetails d) {
    final bool wasDragging = _dragging;
    _reset();
    if (wasDragging) widget.onLongPressEnd?.call(d);
  }

  void _handleLongPressCancel() {
    final bool wasDragging = _dragging;
    _reset();
    if (wasDragging) widget.onLongPressCancel?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bool dragWired = widget.onLongPressStart != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: widget.excludeFromSemantics,
      // A hold that already opened the editor is not also a tap when the finger lifts.
      onTap: widget.onTap == null ? null : () => widget.hold.fired ? null : widget.onTap!(),
      onLongPressStart: dragWired ? _handleLongPressStart : null,
      onLongPressMoveUpdate: dragWired ? _handleLongPressMove : null,
      onLongPressEnd: dragWired ? _handleLongPressEnd : null,
      onLongPressCancel: dragWired ? _handleLongPressCancel : null,
      // Bug #12 (2026-09-26 QA pass): measured 20dp tall on a real device —
      // just the title text's own line height, since `widget.child`'s row
      // sizes to its content, not the card's full height. The enclosing
      // Row (list_row.dart's `card`) gives this a loose height constraint
      // (default crossAxisAlignment.center), so forcing a 48dp minimum
      // here grows the tap area — and the row around it — without any
      // extra alignment wrapper: a Row forced taller than its own content
      // already centers that content within the extra space.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: FmSpacing.tapTargetMinAndroid),
        child: widget.child,
      ),
    );
  }
}

class _Checkbox extends StatelessWidget {
  const _Checkbox({
    required this.checked,
    required this.boxSize,
    required this.iconSize,
    this.onChanged,
  });

  final bool checked;
  final double boxSize;
  final double iconSize;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    // STITCH-HANDOVER.md §2.4: a filled `rounded-lg` square, not a
    // bordered/transparent box — idle = a plain gray fill
    // (`surfaceContainer`), checked = a mint `secondaryContainer` fill with
    // an `onSecondaryContainer` glyph (not the brand `green`). Stitch's real
    // markup is `w-6 h-6 rounded-lg` — a fixed 24px box with an 8px corner
    // radius (a 1:3 radius-to-size ratio). This used to hardcode 8px
    // regardless of `boxSize`, so at the app's default "medium" density
    // (21px box, per `FmSpacing.itemRow`) an 8px corner reads as nearly a
    // full circle, not Stitch's rounded square — confirmed live on
    // `FoodManager_API35` 2026-09-17, screenshot showed a plain circle.
    // Scaling the radius with `boxSize` keeps Stitch's proportions at every
    // density, not just the one round 3 happened to eyeball.
    final Widget visual = DecoratedBox(
      decoration: BoxDecoration(
        color: checked ? context.fmColors.secondaryContainer : context.fmColors.surfaceContainer,
        borderRadius: BorderRadius.circular(boxSize / 3),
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
                      color: context.fmColors.onSecondaryContainer,
                    ),
                  ),
                ),
              )
            : null,
      ),
    );

    // A real 48dp layout footprint (not a same-size SizedBox wrapping an
    // OverflowBox) so the 48dp target is actually hit-testable: RenderBox's
    // default hitTest rejects any position outside its own reported size
    // before ever reaching children, so an OverflowBox nested in a smaller
    // SizedBox never received off-glyph taps despite "painting" larger.
    return SizedBox(
      width: FmSpacing.tapTargetMinAndroid,
      height: FmSpacing.tapTargetMinAndroid,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onChanged == null
            ? null
            : () {
                // The single most frequent tap in the app — a light tick
                // confirms it registered without the user needing to look
                // (MOTION-HAPTICS-SOUND-AUDIT.md §1).
                HapticFeedback.selectionClick();
                onChanged!(!checked);
              },
        child: Center(child: visual),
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
      oldDelegate.renderedSize != renderedSize || oldDelegate.color != color;
}

/// Not exported from `design.dart` — this isn't an independent design
/// component (see the file header), just named instead of underscore
/// -private so widget tests can assert on it directly.
///
/// Reserves a real `FmSpacing.tapTargetMinAndroid` (48dp) layout footprint
/// — not just a same-size box wrapping an `OverflowBox` — with the smaller
/// visual glyph centred inside, so the enclosing row's long-press drag
/// detector (which sizes itself from this widget's layout footprint, see
/// `FmListRow`'s `textAndGrip` region) actually gets a 48dp hit region
/// rather than one bounded by the glyph's own visual size (FR-004, L-3).
/// `_Checkbox` uses the same real-footprint pattern; an earlier
/// `OverflowBox`-based version painted a 48dp area without it being
/// hit-testable — `RenderBox.hitTest` rejects any position outside a
/// widget's own reported size before ever calling `hitTestChildren`, so an
/// `OverflowBox` nested in a smaller `SizedBox` never received off-glyph
/// taps (see spec 010's `shopping_list_page_reorder_test.dart` T038).
class FmRowDragGrip extends StatelessWidget {
  const FmRowDragGrip({required this.size, this.active = false, super.key});

  final double size;

  /// Tints green while the row is lifted (`gripStyle.color` in the
  /// prototype).
  final bool active;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: FmSpacing.tapTargetMinAndroid,
      height: FmSpacing.tapTargetMinAndroid,
      child: Center(
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _SixDotPainter(
              color: active ? context.fmColors.green : context.fmColors.textDisabled,
            ),
          ),
        ),
      ),
    );
  }
}

class _SixDotPainter extends CustomPainter {
  const _SixDotPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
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
      oldDelegate.color != color;
}

/// Static status indicator shown in place of the grip on a locked row (the
/// category-management screen's "Uncategorised" row) — a rectangular tag
/// with a padlock glyph and label. Moved here from
/// `category_management_page.dart` (spec 010) and restyled onto
/// `context.fmColors.surfaceLocked`/`context.fmColors.border`/`context.fmColors.textFaint` (no
/// `AppColors`). Exported from `design.dart` (unlike the private-but-named
/// [FmRowDragGrip]) since it is conceptually part of this row's public
/// surface, even though it is only ever reached via [FmRowTrailing.locked].
class FmRowLockedBadge extends StatelessWidget {
  const FmRowLockedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: context.fmColors.surfaceLocked,
        border: Border.all(color: context.fmColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 12,
            height: 12,
            child: CustomPaint(painter: _PadlockPainter(color: context.fmColors.textFaint)),
          ),
          const SizedBox(width: 5),
          Text(
            'LOCKED',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: context.fmColors.textFaint,
            ),
          ),
        ],
      ),
    );
  }
}

/// 12x12 padlock outline (shackle arc + body rect), stroke `context.fmColors.textFaint`
/// width 2 — ported as-is from `category_management_page.dart`'s
/// `_PadlockPainter`.
class _PadlockPainter extends CustomPainter {
  const _PadlockPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const double bodyTop = 5.2;
    final Rect body = Rect.fromLTWH(1, bodyTop, size.width - 2, size.height - bodyTop - 0.6);
    canvas.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(1)), paint);

    final Rect shackleRect = Rect.fromLTWH(2.6, 0.6, size.width - 5.2, 8);
    canvas.drawArc(shackleRect, 3.4, 2.7, false, paint);
  }

  @override
  bool shouldRepaint(covariant _PadlockPainter oldDelegate) =>
      oldDelegate.color != color;
}
