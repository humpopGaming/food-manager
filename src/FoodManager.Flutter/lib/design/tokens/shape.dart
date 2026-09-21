// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), tokens/spacing.css (radii) and
// `Food Manager.dc.html`'s inline styles (border/stroke widths, which
// aren't named CSS custom properties in this project), read 2026-08-09.
//
// Only the values `ItemRow` actually uses are ported here (YAGNI per the
// project constitution) — e.g. `--fm-radius-sheet`/`--fm-radius-pill` are
// real tokens but unused until a component that needs them is built.
library;

import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';

class FmRadius {
  const FmRadius._();

  /// Rows/blocks — `--fm-radius-none`.
  static const double none = 0;

  /// Bottom-sheet top corners — `--fm-radius-sheet` (`tokens/spacing.css`),
  /// confirmed by every sheet's own inline `borderTopLeftRadius`/
  /// `borderTopRightRadius: '16px'` in `Food Manager.dc.html`.
  static const double sheet = 16;

  /// Confirm-dialog buttons (Cancel/Delete/Leave/Remove) — `--fm-radius-md`
  /// (`tokens/spacing.css`, "confirm dialogs, share-code box"), confirmed
  /// by every confirm dialog's own inline button `border-radius:8px` in
  /// `Food Manager.dc.html` (`CONFIRM DELETE LIST`/`CONFIRM LEAVE LIST`/
  /// `CONFIRM REMOVE PERSON` blocks). See
  /// `specs/008-design-system-component-library/extractions/
  /// ConfirmDialogs.md` §1 for the full trace, including the discrepancy
  /// noted below.
  static const double dialogButton = 8;

  /// Confirm-dialog card corners — `border-radius:14px` on every confirm
  /// dialog's own card `<div>` in `Food Manager.dc.html`. NOT
  /// `--fm-radius-md` (8px) despite `tokens/spacing.css`'s comment
  /// "confirm dialogs, share-code box" appearing to describe this value —
  /// that 8px token is what the dialog's own *buttons* use (see
  /// [dialogButton]), not the card. The card's actual 14px numerically
  /// matches `--fm-radius-lg` ("quantity steppers") but isn't sourced from
  /// that token either — it's a bespoke inline value on the dialog markup.
  /// Per spec.md's ground-truth hierarchy the live prototype (higher
  /// authority) wins over the token file's comment; flagged for owner
  /// confirmation that the spacing.css comment is stale/mislabeled.
  static const double dialog = 14;

  /// `--fm-radius-pill` — fully-rounded pill shapes (`FmChip`).
  static const double pill = 9999;

  /// App redesign (Stitch, spec 014 round 2): individual item-row cards and
  /// their enclosing category container — no prototype source (Stitch
  /// supersedes it per the project's Design Source of Truth hierarchy).
  /// Matches `DESIGN.md`'s `rounded.md`/`rounded.lg` numeric scale even
  /// though this track otherwise overrides `DESIGN.md`'s flat, shadow-less
  /// item-row spec for colors/shadow (see `list_row.dart`'s `cardStyle`
  /// doc comment) — the *numbers* still line up, just not the "no shadow"
  /// rule.
  static const double card = 12;
  static const double cardOuter = 16;
}

class FmBorderWidth {
  const FmBorderWidth._();

  /// Row-to-row divider (`1px solid var(--fm-border-subtle)`).
  static const double divider = 1;

  /// Left accent border on the row (`3px solid ...`), also the category
  /// header's bottom rule.
  static const double active = 3;

  /// Checkbox outline, both idle and checked (`2px solid ...`).
  static const double checkbox = 2;

  /// Checkmark glyph stroke, defined in the source SVG's 24x24 viewBox
  /// (`stroke-width="3.2"`) — scale by the rendered icon size / 24 when
  /// painting at a smaller size.
  static const double checkGlyphStrokeAt24 = 3.2;
}

/// Drag-to-reorder visuals, from `Food Manager.dc.html`'s `enrich()`
/// lifted-row `fgStyle` and sibling-displacement `fgStyle`.
class FmMotion {
  const FmMotion._();

  /// `transition: transform .2s cubic-bezier(.2,.8,.2,1)` — applied to
  /// rows displaced out of the way while a sibling is being dragged.
  static const Duration displace = Duration(milliseconds: 200);
  static const Curve displaceCurve = Cubic(0.2, 0.8, 0.2, 1);

  /// `FmAddListBar` submit button's background-color transition. The
  /// prototype's `addListBtnStyle` object literal sets `transition` twice
  /// (`'background 150ms ease'`, then later in the same literal
  /// `'background .12s ease'`) — in a JS object literal the later
  /// duplicate key wins, so the *effective* value is `120ms`, not `150ms`.
  /// See `specs/008-design-system-component-library/extractions/
  /// ListsHome.md` §1/§6 for the full trace.
  static const Duration addButtonBg = Duration(milliseconds: 120);
  static const Curve addButtonBgCurve = Curves.easeInOut;

  /// Bottom-sheet open/close transform, from every sheet's own
  /// `listActionsSheetStyle`-shaped `transition: transform .28s
  /// cubic-bezier(.22,.9,.32,1)` (suppressed to `none` while the handle is
  /// actively being dragged) — see
  /// `specs/008-design-system-component-library/extractions/
  /// ListActionsSheet.md` §6. Reused for the drag-to-dismiss handle's
  /// snap-back-to-rest animation when a drag doesn't cross
  /// [sheetDragDismissThreshold].
  static const Duration sheetOpen = Duration(milliseconds: 280);
  static const Curve sheetOpenCurve = Cubic(0.22, 0.9, 0.32, 1);

  /// Backdrop fade, `transition: background .25s ease` — same source.
  static const Duration sheetBackdrop = Duration(milliseconds: 250);

  /// Drag-to-dismiss release threshold (`if (dy > 80) close()`), in
  /// logical pixels — same source.
  static const double sheetDragDismissThreshold = 80;

  /// `FmShareListSheet`'s code-reveal color+scale transition
  /// (`shareCodeTextStyle`'s `transition: color .35s ease, transform .35s
  /// ease`) — see `specs/008-design-system-component-library/extractions/
  /// ShareListSheet.md` §6.
  static const Duration codeReveal = Duration(milliseconds: 350);
  static const Curve codeRevealCurve = Curves.easeOut;

  /// `FmCategoryRow`'s swipe-to-delete snap-back/exit transition
  /// (`transform .19s ease`, `catMove`/`catUp`/`deleteCat`) — `Curves.ease`
  /// is Flutter's exact `Cubic(0.25, 0.1, 0.25, 1.0)` equivalent of CSS's
  /// `ease` keyword. See `specs/008-design-system-component-library/
  /// extractions/CategoriesPage.md` §6.
  static const Duration categorySwipe = Duration(milliseconds: 190);
  static const Curve categorySwipeCurve = Curves.ease;

  /// Shopping-list progress bar fill (`progressStyle: transition: width
  /// .25s ease`) — see `ShoppingListScreen.md` §1. The pre-migration page
  /// widget used 350ms/`easeOut`; this corrects it to the prototype's
  /// actual 250ms/`ease`.
  static const Duration progressBar = Duration(milliseconds: 250);
  static const Curve progressBarCurve = Curves.ease;

  /// Checked-items section chevron rotation (`chevronStyle: transition:
  /// transform .2s ease`) — see `ShoppingListScreen.md` §1.
  static const Duration checkedChevron = Duration(milliseconds: 200);
  static const Curve checkedChevronCurve = Curves.ease;

  /// `FmEditItemSheet`'s "More options" chevron rotation
  /// (`moreOptionsChevronStyle: transition: transform .2s ease`) — see
  /// `EditItemSheet.md` §6. Same numbers as [checkedChevron] but kept as a
  /// separate constant since it traces to a different prototype style
  /// object, per this project's established "same value, different
  /// semantic source, separate token" convention (see [categorySwipe]'s own
  /// comment for precedent).
  static const Duration moreOptionsChevron = Duration(milliseconds: 200);
  static const Curve moreOptionsChevronCurve = Curves.ease;

  /// `FmEditItemSheet`'s collapsible note field max-height transition
  /// (`noteFieldWrapStyle: transition: 'max-height .28s
  /// cubic-bezier(.22,.9,.32,1), opacity .2s ease'` — the max-height half).
  /// See `EditItemSheet.md` §6.
  static const Duration noteFieldExpand = Duration(milliseconds: 280);
  static const Curve noteFieldExpandCurve = Cubic(0.22, 0.9, 0.32, 1);

  /// The same `noteFieldWrapStyle` transition's opacity half (`opacity .2s
  /// ease`) — kept as its own constant, animated independently of
  /// [noteFieldExpand] since the CSS itself declares two separate
  /// transitions on two separate properties.
  static const Duration noteFieldOpacity = Duration(milliseconds: 200);
  static const Curve noteFieldOpacityCurve = Curves.ease;

  /// `FmToast`'s slide-up entrance, `animation: mbToastIn .18s ease` (every
  /// kind, `Food Manager.dc.html` lines 16-17/1873/1885/1893). See
  /// `specs/008-design-system-component-library/extractions/
  /// ToastNotifications.md` §6.
  static const Duration toastEnter = Duration(milliseconds: 180);
  static const Curve toastEnterCurve = Curves.ease;

  /// `undo`-kind toast auto-dismiss window, also the countdown bar's own
  /// drain duration (`animation: mbShrink 4s linear forwards` — hard-coded
  /// to the same 4000ms as the dismiss `setTimeout`, `showToast` line 1026).
  /// Reused for both the dismiss `Timer` and the bar's `AnimationController`
  /// so they cannot drift apart — see `ToastNotifications.md` §9.
  static const Duration toastUndoDismiss = Duration(milliseconds: 4000);
  static const Curve toastCountdownCurve = Curves.linear;

  /// `info`/`added`-kind toast auto-dismiss window (`showToast` line 1026:
  /// `t.kind === 'undo' ? 4000 : 2600`).
  static const Duration toastInfoDismiss = Duration(milliseconds: 2600);
}

class FmShadow {
  const FmShadow._();

  /// `boxShadow: '0 22px 46px rgba(0,0,0,.72)'` on the lifted (mid-drag)
  /// row.
  static const List<BoxShadow> rowLifted = [
    BoxShadow(color: Color(0xB8000000), blurRadius: 46, offset: Offset(0, 22)),
  ];

  /// `boxShadow: '0 -18px 40px rgba(0,0,0,.5)'` — every bottom sheet's own
  /// shadow (`listActionsSheetStyle`/`shareSheetStyle`, etc.).
  static const List<BoxShadow> sheet = [
    BoxShadow(color: Color(0x80000000), blurRadius: 40, offset: Offset(0, -18)),
  ];

  /// `0 1px 8px rgba(30,41,59,0.04)` — the Stitch "Shopping List - Context
  /// Menu Open" header's own hairline shadow, used for the shopping-list add
  /// bar (spec 014) in place of the heavy [sheet] shadow.
  static const List<BoxShadow> subtle = [
    BoxShadow(color: Color(0x0A1E293B), blurRadius: 8, offset: Offset(0, 1)),
  ];

  /// `boxShadow: '0 18px 40px rgba(0,0,0,.6)'` — every confirm dialog's own
  /// card (`CONFIRM DELETE LIST`/`CONFIRM LEAVE LIST`/`CONFIRM REMOVE
  /// PERSON` blocks in `Food Manager.dc.html`), identical across all three.
  static const List<BoxShadow> dialog = [
    BoxShadow(color: Color(0x99000000), blurRadius: 40, offset: Offset(0, 18)),
  ];

  /// Confirm-dialog backdrop — `background: rgba(0,0,0,0.55)`, identical
  /// across all three confirm dialogs in `Food Manager.dc.html`.
  static const Color dialogBarrier = Color(0x8C000000);

  /// App redesign (Stitch, spec 014 round 2) card shadow — same two-layer
  /// offset/blur recipe as `DESIGN.md`'s "Cards / grouped rows" shadow
  /// (`0 1px 2px rgba(...,.04), 0 8px 24px rgba(...,.06)`), with a neutral
  /// black tint instead of `DESIGN.md`'s warm-paper tint (this track's
  /// palette is Stitch's cooler green/white, not `DESIGN.md`'s warm
  /// off-white — see `list_row.dart`'s `cardStyle` doc comment for why the
  /// numbers are reused but the color rule isn't).
  static const List<BoxShadow> card = [
    BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x0F000000), blurRadius: 24, offset: Offset(0, 8)),
  ];
}

/// Drag-to-reorder engine tuning, spec 010 (`FmReorderableRowList`).
///
/// - `liftScale` ports the `1.03` literal that used to live duplicated in
///   `item_row.dart` and both pages' `_dragProxyDecorator` — same value,
///   now named once.
/// - `autoScrollEdge`/`autoScrollMaxVelocity` have **no prototype source**:
///   confirmed absent in `specs/008-design-system-component-library/
///   extractions/ItemRow.md` §4 ("none observed: no `scrollTop`/`scrollBy`/
///   `scrollIntoView`/`IntersectionObserver` anywhere in the file"). They
///   are a mandated Android addition for spec 010's FR-011 (auto-scroll
///   near the viewport edges), not a ported value — flagged for owner
///   confirmation on-device (spec 010 tasks.md T048/T049).
class FmDrag {
  const FmDrag._();

  /// Scale applied to the lifted (mid-drag) row.
  static const double liftScale = 1.03;

  /// Distance (dp) from the viewport's top/bottom edge within which a drag
  /// triggers auto-scroll.
  static const double autoScrollEdge = 56;

  /// Auto-scroll speed (dp/s) at full edge proximity; ramps linearly from 0.
  static const double autoScrollMaxVelocity = 720;

  /// Lifted-row drag tilt (spec 014 polish, no prototype source — same
  /// "mandated Android addition" status as [autoScrollEdge]/
  /// [autoScrollMaxVelocity] above). While a row is being long-press
  /// -dragged, it rotates a few degrees in the direction of travel so the
  /// leading edge appears to pull ahead and the far edge trails slightly
  /// behind, like a card dragged across a table rather than a rigid block
  /// translating in a straight line. Kept deliberately small
  /// ([maxTiltDegrees]) per DESIGN.md's restrained motion philosophy — a
  /// texture, not a showy effect.
  static const double maxTiltDegrees = 2.5;

  /// Pointer speed (px/s) at which [maxTiltDegrees] is reached; tilt scales
  /// linearly below this and clamps at it, so a slow drag barely tilts and
  /// a fast flick reaches the cap. Recalibrated down from an initial 900
  /// (2026-09-18 device verification on `FoodManager_API35`): a real,
  /// unhurried long-press-drag-to-reorder — the actual gesture this
  /// feature targets — instantaneously runs at roughly 150-500px/s, which
  /// against the original 900 threshold produced under 1.5° even at a
  /// brisk pace and was imperceptible on-device at a typical deliberate
  /// pace. 350 puts a normal reorder drag in the middle-to-upper part of
  /// the range rather than pinned near zero.
  static const double tiltVelocityForMaxDegrees = 350;

  /// How long the pointer must sit still (no `onDragUpdate`) before the
  /// tilt eases back to flat — a drag has no "velocity" between discrete
  /// pointer events, only at them, so this is what makes the row settle
  /// level again when the finger pauses rather than freezing at its last
  /// tilt.
  static const Duration tiltSettleDelay = Duration(milliseconds: 120);

  /// Both the reactive tilt-up and the settle-back-to-flat use the same
  /// short, snappy transition — `AnimatedRotation`'s own duration, applied
  /// on every change to the target angle.
  static const Duration tiltDuration = Duration(milliseconds: 100);
  static const Curve tiltCurve = Curves.easeOut;
}
