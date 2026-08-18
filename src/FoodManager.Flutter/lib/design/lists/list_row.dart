// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// "LISTS HOME" block (lines ~150-187) and its `listsView` builder /
// `listRowDown`/`listRowMove`/`listRowUp`/`listRowTap`/`listRowCancel`
// event handlers (lines ~1451-1543), read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/ListsHome.md`.
//
// Flagged per the spec's Design Source of Truth section, same as
// `category_header.dart`/`nav/top_nav_bar.dart`: no `components/lists/
// ListRow.*` exists in this project's inventory (`components/lists/
// ItemRow` and `components/lists/CategoryRow` are different elements) —
// this is derived directly from the prototype. Please confirm this
// matches intent before it's treated as settled.
//
// Translation decisions (see the extraction spec for the full trace):
// - Name/progress text styles are numerically identical to `FmItemRow`'s
//   large-density `nameStyle`/`qtyStyle` (16px/w600/-0.1 tracking, and
//   mono/12px/w500/tabular respectively — list rows are not
//   density-scaled at all in the prototype, confirmed by grep), so this
//   widget reuses `FmTypography.itemName(FmDensity.large)`/
//   `FmTypography.qty(FmDensity.large)` rather than defining new styles.
// - The drag grip reuses `ItemRowDragGrip` directly (six-dot glyph,
//   green-when-active/textDisabled-when-idle) rather than a duplicate
//   painter — its size (18px) matches `FmSpacing.itemRow[FmDensity.large]
//   !.gripSize` exactly, so that token is reused too instead of a new
//   literal.
// - Unlike `FmItemRow`, the grip is unconditional (no `checked` state
//   exists for a list — the prototype's `row.gripStyle` div is not
//   wrapped in any `sc-if`, unlike `item.showGrip`).
// - The owner-badge ("received from someone else") and shared-badge
//   ("shared by this device") states are mutually exclusive in the
//   prototype's own data model, ported as a single `FmListRowBadge` enum
//   rather than two independent booleans.
// - Tap-vs-double-tap disambiguation (open list vs. open list-actions
//   sheet) is delegated entirely to Flutter's own `InkWell`
//   `onTap`/`onDoubleTap` gesture-arena handling, whose default timeout
//   (`kDoubleTapTimeout`, 300ms) already matches the prototype's own
//   manually-timed 300ms window — no bespoke timer needed. This mirrors
//   `lib/pages/lists_home_page.dart`'s pre-existing implementation.
// - Long-press-and-hold-to-drag reordering is **preserved unchanged**
//   from `lib/pages/lists_home_page.dart`'s pre-existing
//   `ReorderableListView.builder(buildDefaultDragHandles: false, ...)` +
//   `ReorderableDelayedDragStartListener` mechanism, per the owner's
//   explicit instruction not to rebuild working drag mechanics from the
//   prototype's own (different) pointer-event drag engine. This widget
//   takes the row's `index` and wraps its own grip zone in
//   `ReorderableDelayedDragStartListener` internally so any caller using
//   it inside a `ReorderableListView.builder` gets the same mechanism.
// - While `dragging`, only the background (→ `colors.border`) and grip
//   tint (→ `colors.green`) are swapped, matching the prototype's
//   `fgStyle`. The prototype's additional `scale(1.03)` +
//   `rgba(0,0,0,.72)` box-shadow while lifted is deliberately **not**
//   ported here: `ReorderableListView`'s own default `proxyDecorator`
//   already elevates/shadows the dragged item during a native Flutter
//   reorder drag, and layering a second independent shadow/scale on top
//   risks a visibly doubled effect with no screenshot available to
//   verify against. Flagged in the extraction spec for owner
//   confirmation after viewing it live.
library;

import 'package:flutter/material.dart';

import '../list/item_row.dart' show ItemRowDragGrip;
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// Which (mutually exclusive) badge [FmListRow] shows, per the prototype's
/// `list.owner` (received from someone else) vs. `list.sharedWith.length >
/// 0` (shared by this device) data model.
enum FmListRowBadge {
  /// No badge — a private, unshared list.
  none,

  /// This device received the list from someone else. Non-interactive
  /// (the prototype's `ownerBadgeStyle` div has no `onClick`).
  ownedByOther,

  /// This device owns the list and has shared it with others. Tappable —
  /// opens the collaborators view.
  shared,
}

/// One row of the Lists Home list-of-lists: name, progress ("d/t items" /
/// "Empty"), an optional owner/shared badge, and a drag grip. See
/// `specs/008-design-system-component-library/extractions/ListsHome.md`
/// for the full anatomy/behavior extraction this implements.
///
/// Designed to be used as the `itemBuilder` content of a
/// `ReorderableListView.builder(buildDefaultDragHandles: false, ...)` —
/// [index] wires the internal drag-handle listener to that list's
/// existing reorder mechanism (see the file header for why that mechanism
/// itself is preserved unchanged rather than rebuilt here). Tap and
/// double-tap are exposed as plain callbacks; wrap this widget in the
/// caller's own gesture handling (e.g. a swipe-tease) as needed, same as
/// `lib/pages/lists_home_page.dart` already does.
class FmListRow extends StatelessWidget {
  const FmListRow({
    required this.index,
    required this.name,
    required this.itemCount,
    required this.checkedCount,
    this.badge = FmListRowBadge.none,
    this.dragging = false,
    this.onTap,
    this.onDoubleTap,
    this.onBadgeTap,
    super.key,
  });

  /// This row's index in the backing list — wires
  /// `ReorderableDelayedDragStartListener`, nothing else.
  final int index;

  final String name;

  /// Total item count. `0` renders the progress line as "Empty" rather
  /// than "0/0 items" (`lt ? ... : 'Empty'` in the prototype).
  final int itemCount;

  /// How many of [itemCount] are checked/purchased.
  final int checkedCount;

  final FmListRowBadge badge;

  /// True only for the one row currently being long-press-dragged
  /// (`lifted` in the prototype).
  final bool dragging;

  /// `listRowTap`'s single-tap outcome — open the list.
  final VoidCallback? onTap;

  /// `listRowTap`'s double-tap outcome — open the list-actions sheet.
  final VoidCallback? onDoubleTap;

  /// `row.onSharedClick` — only meaningful when [badge] is
  /// [FmListRowBadge.shared] (the owner badge is never tappable).
  final VoidCallback? onBadgeTap;

  String get _meta =>
      itemCount == 0 ? 'Empty' : '$checkedCount/$itemCount items';

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final Color background = dragging ? colors.border : colors.surfaceCard;

    final Widget grip = ReorderableDelayedDragStartListener(
      index: index,
      child: SizedBox(
        width: FmSpacing.tapTargetMinAndroid,
        height: FmSpacing.tapTargetMinAndroid,
        child: Center(
          child: ItemRowDragGrip(
            size: FmSpacing.itemRow[FmDensity.large]!.gripSize,
            active: dragging,
            colors: colors,
          ),
        ),
      ),
    );

    return Material(
      color: background,
      child: InkWell(
        onTap: onTap,
        onDoubleTap: onDoubleTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: colors.border,
              width: FmBorderWidth.divider,
            ),
          ),
          padding: const EdgeInsets.all(FmSpacing.listRowPad),
          child: Row(
            spacing: FmSpacing.listRowGap,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FmTypography.itemName(FmDensity.large)
                          .copyWith(color: colors.textHi),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        _meta,
                        style: FmTypography.qty(FmDensity.large)
                            .copyWith(color: colors.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
              if (badge == FmListRowBadge.ownedByOther)
                _ListRowBadge(
                  key: const Key('fm-list-row-owner-badge'),
                  colors: colors,
                  painter: _ReceivedPainter(color: colors.yellow),
                ),
              if (badge == FmListRowBadge.shared)
                _ListRowBadge(
                  key: const Key('fm-list-row-shared-badge'),
                  colors: colors,
                  onTap: onBadgeTap,
                  painter: _SharedPainter(color: colors.textSecondary),
                ),
              grip,
            ],
          ),
        ),
      ),
    );
  }
}

class _ListRowBadge extends StatelessWidget {
  const _ListRowBadge({
    required this.colors,
    required this.painter,
    this.onTap,
    super.key,
  });

  final FmColorScheme colors;
  final CustomPainter painter;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Widget badge = Container(
      width: FmSpacing.listRowBadgeSize,
      height: FmSpacing.listRowBadgeSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.canvas,
        border: Border.all(color: colors.border),
      ),
      child: SizedBox(
        width: FmSpacing.listRowBadgeIconSize,
        height: FmSpacing.listRowBadgeIconSize,
        child: CustomPaint(painter: painter),
      ),
    );

    if (onTap == null) {
      return badge;
    }
    return Material(
      type: MaterialType.transparency,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: badge),
    );
  }
}

/// Owner badge glyph: `M9 10L4 15l5 5` + `M4 15h11a5 5 0 0 0 5-5V4`, 24x24
/// viewBox, `stroke-width:1.8`.
class _ReceivedPainter extends CustomPainter {
  const _ReceivedPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);
    final Radius r = Radius.circular(5 * s);

    canvas.drawPath(
      Path()
        ..moveTo(9 * s, 10 * s)
        ..lineTo(4 * s, 15 * s)
        ..lineTo(9 * s, 20 * s),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(4 * s, 15 * s)
        ..lineTo(15 * s, 15 * s)
        ..arcToPoint(pt(20, 10), radius: r, clockwise: false)
        ..lineTo(20 * s, 4 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ReceivedPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Shared badge glyph: the same two-person "users" icon as `TopNavBar`'s
/// collaborators icon (`M17 21v-2a4 4 0 0 0-4-4H7a4 4 0 0 0-4 4v2`, circle
/// `cx9 cy7 r4`, `M23 21v-2a4 4 0 0 0-3-3.87`, `M16 3.13a4 4 0 0 1 0
/// 7.75`), duplicated here rather than shared as a single painter class
/// since `TopNavBar`'s is private to that file.
class _SharedPainter extends CustomPainter {
  const _SharedPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);
    Radius r(double v) => Radius.circular(v * s);

    final Path body = Path()
      ..moveTo(17 * s, 21 * s)
      ..lineTo(17 * s, 19 * s)
      ..arcToPoint(pt(13, 15), radius: r(4), clockwise: false)
      ..lineTo(7 * s, 15 * s)
      ..arcToPoint(pt(3, 19), radius: r(4), clockwise: false)
      ..lineTo(3 * s, 21 * s);
    canvas.drawPath(body, paint);

    canvas.drawCircle(pt(9, 7), 4 * s, paint);

    final Path secondShoulder = Path()
      ..moveTo(23 * s, 21 * s)
      ..lineTo(23 * s, 19 * s)
      ..arcToPoint(pt(20, 15.13), radius: r(4), clockwise: false);
    canvas.drawPath(secondShoulder, paint);

    final Path secondHead = Path()
      ..moveTo(16 * s, 3.13 * s)
      ..arcToPoint(pt(16, 10.88), radius: r(4), clockwise: true);
    canvas.drawPath(secondHead, paint);
  }

  @override
  bool shouldRepaint(_SharedPainter oldDelegate) => oldDelegate.color != color;
}
