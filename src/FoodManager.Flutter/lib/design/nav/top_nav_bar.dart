// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `<!-- TOP NAV -->` block (back button / title / collaborators icon /
// share icon / overflow "kebab" button + its popover menu) and the
// `render()` logic that derives `showBack`/`navTitle`/`showCollabIcon`/
// `showListNavActions`/`contextMenuOptions`/`showContextMenu` per screen,
// read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/TopNavBar.md`.
//
// Flagged per the spec's Design Source of Truth section, same as
// `category_header.dart`: no `components/nav/TopNavBar.*` exists in this
// project's inventory — this is derived directly from the prototype.
// Please confirm this matches intent before it's treated as settled.
//
// Translation decisions:
// - This widget takes already-resolved `title`/`showBackButton`/icon
//   visibility/`menuOptions` as plain parameters, exactly like
//   `FmItemRow`/`FmCategoryHeader` — it does not re-derive them from any
//   app-wide state machine. The prototype is a single-page app where one
//   `render()` computes all of this from global state; this Flutter app
//   (CLAUDE.md: a single `Navigator` stack, push/pop, no named routes)
//   instead gives each of those "screens" its own page, so each page is
//   responsible for passing the right values — see the extraction spec's
//   §5 table for exactly what each page should pass.
// - The overflow ("kebab") menu is built on Flutter's `PopupMenuButton`,
//   per FR-005's preference for it: it already dismisses on an outside tap
//   (matching the prototype's full-screen backdrop + `closeContextMenu`)
//   and already closes itself when an item is selected (matching every
//   observed `onSelect` handler also setting `contextMenuOpen: false`) —
//   no bespoke positioning/animation was needed. Its default open/close
//   transition (a brief fade+scale) has no prototype source — the
//   prototype's menu has no CSS `transition` at all, it just mounts/
//   unmounts instantly (see extraction §6) — but shipping literally zero
//   animation would read as broken on Android, so Material's default
//   stands as the idiomatic replacement rather than being suppressed.
// - Icons are exact ported SVG paths (`CustomPainter`s below), matching
//   the prototype's stroke widths, per the spec's icon assumption — no
//   icon-font package is used, same as `ItemRow`'s checkmark/drag-grip.
// - Touch targets: the checkbox in `ItemRow` gets a guaranteed 48dp hit
//   area via `OverflowBox` because it has room to spare. This bar's
//   buttons do NOT get the same treatment — they sit only 6px apart
//   (`gap:6px`) at 36–40px wide, so expanding every one to a full 48dp
//   square would make neighboring buttons' hit areas overlap each other,
//   and expanding only vertically would grow the bar past its prototype
//   -measured 60px height. Neither trade-off has a source to resolve it
//   (no screenshot of this element locally, see the extraction spec's
//   header), so visual footprint is kept prototype-exact and the 48dp
//   mandate is NOT applied here. **Flagged for owner confirmation** —
//   this is a deliberate, documented deviation, not an oversight.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// One row of [FmTopNavBar]'s overflow menu — a `{ label, onSelect }`-shaped
/// item the caller supplies, since "dynamic options" means different
/// screens show entirely different menus (see the extraction spec's §5).
class FmTopNavBarMenuOption {
  const FmTopNavBarMenuOption({
    required this.label,
    required this.onSelect,
    this.danger = false,
  });

  final String label;
  final VoidCallback onSelect;

  /// Renders the row in `colors.red` instead of `colors.textPrimary`
  /// (`menuRowStyle(danger)` in the prototype) — e.g. "Delete list",
  /// "Leave list".
  final bool danger;
}

/// The shared top nav bar rendered at the top of every screen: a
/// conditional back button, the screen title, conditional collaborators/
/// share icons, and a conditional overflow menu with caller-supplied
/// dynamic options. See
/// `specs/008-design-system-component-library/extractions/TopNavBar.md`
/// for the full anatomy/behavior extraction this implements.
class FmTopNavBar extends StatelessWidget {
  const FmTopNavBar({
    required this.title,
    this.showBackButton = false,
    this.onBack,
    this.showCollaboratorsIcon = false,
    this.onCollaboratorsTap,
    this.showShareIcon = false,
    this.onShareTap,
    this.menuOptions = const <FmTopNavBarMenuOption>[],
    super.key,
  });

  /// `navTitle` — the screen title. Single line, ellipsis-truncated.
  final String title;

  /// `showBack`. Caller-decided (see file header) rather than inferred
  /// from `Navigator.canPop()`.
  final bool showBackButton;

  /// `goBack`. Ignored (button renders but does nothing) if
  /// [showBackButton] is true and this is left null — callers should
  /// always supply both together.
  final VoidCallback? onBack;

  /// `showCollabIcon`.
  final bool showCollaboratorsIcon;

  /// `openCollabFromNav`.
  final VoidCallback? onCollaboratorsTap;

  /// `showListNavActions`.
  final bool showShareIcon;

  /// `shareFromTopNav`.
  final VoidCallback? onShareTap;

  /// `contextMenuOptions`. An empty list hides the overflow button
  /// entirely (`showContextMenu = contextMenuOptions.length > 0 && ...`).
  final List<FmTopNavBarMenuOption> menuOptions;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;

    return ColoredBox(
      color: colors.canvas,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          FmSpacing.topNavPadLeft,
          FmSpacing.topNavPadTop,
          FmSpacing.topNavPadRight,
          FmSpacing.topNavPadBottom,
        ),
        child: Row(
          spacing: FmSpacing.topNavGap,
          children: <Widget>[
            if (showBackButton)
              _NavIconButton(
                key: const Key('fm-top-nav-back'),
                width: FmSpacing.topNavBackButtonWidth,
                height: FmSpacing.topNavBackButtonHeight,
                onTap: onBack,
                painter: _BackArrowPainter(color: colors.textPrimary),
                iconSize: FmSpacing.topNavBackIconSize,
              ),
            Expanded(
              child: Padding(
                key: const Key('fm-top-nav-title-pad'),
                padding: EdgeInsets.only(
                  left: showBackButton
                      ? FmSpacing.topNavTitlePadWithBack
                      : FmSpacing.topNavTitlePadNoBack,
                ),
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    height: 1.1,
                    color: colors.textHi,
                  ),
                ),
              ),
            ),
            if (showCollaboratorsIcon)
              _NavIconButton(
                key: const Key('fm-top-nav-collab'),
                width: FmSpacing.topNavCollabButtonWidth,
                height: FmSpacing.topNavIconButtonHeight,
                onTap: onCollaboratorsTap,
                painter: _CollaboratorsPainter(color: colors.textSecondary),
                iconSize: FmSpacing.topNavCollabIconSize,
              ),
            if (showShareIcon)
              _NavIconButton(
                key: const Key('fm-top-nav-share'),
                width: FmSpacing.topNavShareButtonWidth,
                height: FmSpacing.topNavIconButtonHeight,
                onTap: onShareTap,
                painter: _SharePainter(color: colors.textSecondary),
                iconSize: FmSpacing.topNavShareIconSize,
              ),
            if (menuOptions.isNotEmpty) _OverflowMenuButton(options: menuOptions, colors: colors),
          ],
        ),
      ),
    );
  }
}

/// A transparent icon button sized to its exact visual footprint (see the
/// file header's touch-target note for why this doesn't use `ItemRow`'s
/// `OverflowBox` 48dp trick). Ripple feedback is the translation for the
/// prototype's `:hover` state (this project has no other hover→press
/// mapping documented yet — `ANDROID_TRANSLATION_GUIDE.md` doesn't exist
/// in this checkout; flagged as a gap, not invented silently).
class _NavIconButton extends StatelessWidget {
  const _NavIconButton({
    required this.width,
    required this.height,
    required this.painter,
    required this.iconSize,
    this.onTap,
    super.key,
  });

  final double width;
  final double height;
  final VoidCallback? onTap;
  final CustomPainter painter;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Center(
            child: SizedBox(
              width: iconSize,
              height: iconSize,
              child: CustomPaint(painter: painter),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverflowMenuButton extends StatelessWidget {
  const _OverflowMenuButton({required this.options, required this.colors});

  final List<FmTopNavBarMenuOption> options;
  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: FmSpacing.topNavOverflowButtonWidth,
      height: FmSpacing.topNavIconButtonHeight,
      child: PopupMenuButton<int>(
        padding: EdgeInsets.zero,
        color: colors.surfaceCard,
        surfaceTintColor: Colors.transparent,
        elevation: 14,
        shadowColor: const Color(0x8C000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FmSpacing.topNavMenuRadius),
          side: BorderSide(color: colors.border),
        ),
        constraints: const BoxConstraints(minWidth: FmSpacing.topNavMenuMinWidth),
        onSelected: (int index) => options[index].onSelect(),
        itemBuilder: (BuildContext context) => <PopupMenuEntry<int>>[
          for (int i = 0; i < options.length; i++)
            PopupMenuItem<int>(
              value: i,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Text(
                options[i].label,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: options[i].danger ? colors.red : colors.textPrimary,
                ),
              ),
            ),
        ],
        child: Center(
          child: SizedBox(
            width: FmSpacing.topNavOverflowIconSize,
            height: FmSpacing.topNavOverflowIconSize,
            child: CustomPaint(painter: _OverflowPainter(color: colors.textMuted)),
          ),
        ),
      ),
    );
  }
}

/// `M19 12H5` + `M12 19l-7-7 7-7`, 24x24 viewBox, `stroke-width:1.8`.
class _BackArrowPainter extends CustomPainter {
  const _BackArrowPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    double x(double v) => size.width * (v / 24);
    double y(double v) => size.height * (v / 24);

    canvas
      ..drawLine(Offset(x(19), y(12)), Offset(x(5), y(12)), paint)
      ..drawPath(
        Path()
          ..moveTo(x(12), y(19))
          ..lineTo(x(5), y(12))
          ..lineTo(x(12), y(5)),
        paint,
      );
  }

  @override
  bool shouldRepaint(_BackArrowPainter oldDelegate) => oldDelegate.color != color;
}

/// Lucide-style two-person "users" glyph, ported from the prototype's exact
/// path data: `M17 21v-2a4 4 0 0 0-4-4H7a4 4 0 0 0-4 4v2`,
/// circle `cx9 cy7 r4`, `M23 21v-2a4 4 0 0 0-3-3.87`,
/// `M16 3.13a4 4 0 0 1 0 7.75`. 24x24 viewBox, `stroke-width:1.8`.
class _CollaboratorsPainter extends CustomPainter {
  const _CollaboratorsPainter({required this.color});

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

    // M17 21 v-2 a4 4 0 0 0 -4 -4 H7 a4 4 0 0 0 -4 4 v2
    final Path body = Path()
      ..moveTo(17 * s, 21 * s)
      ..lineTo(17 * s, 19 * s)
      ..arcToPoint(pt(13, 15), radius: r(4), clockwise: false)
      ..lineTo(7 * s, 15 * s)
      ..arcToPoint(pt(3, 19), radius: r(4), clockwise: false)
      ..lineTo(3 * s, 21 * s);
    canvas.drawPath(body, paint);

    // circle cx9 cy7 r4
    canvas.drawCircle(pt(9, 7), 4 * s, paint);

    // M23 21 v-2 a4 4 0 0 0 -3 -3.87
    final Path secondShoulder = Path()
      ..moveTo(23 * s, 21 * s)
      ..lineTo(23 * s, 19 * s)
      ..arcToPoint(pt(20, 15.13), radius: r(4), clockwise: false);
    canvas.drawPath(secondShoulder, paint);

    // M16 3.13 a4 4 0 0 1 0 7.75
    final Path secondHead = Path()
      ..moveTo(16 * s, 3.13 * s)
      ..arcToPoint(pt(16, 10.88), radius: r(4), clockwise: true);
    canvas.drawPath(secondHead, paint);
  }

  @override
  bool shouldRepaint(_CollaboratorsPainter oldDelegate) => oldDelegate.color != color;
}

/// "Share nodes" glyph: three circles joined by two lines, ported from the
/// prototype's exact path data — circles `18,5,r3` / `6,12,r3` / `18,19,r3`,
/// lines `M8.6 10.6l6.8-3.8` and `M8.6 13.4l6.8 3.8`. 24x24 viewBox,
/// `stroke-width:1.8`.
class _SharePainter extends CustomPainter {
  const _SharePainter({required this.color});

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

    canvas
      ..drawCircle(pt(18, 5), 3 * s, paint)
      ..drawCircle(pt(6, 12), 3 * s, paint)
      ..drawCircle(pt(18, 19), 3 * s, paint)
      ..drawLine(pt(8.6, 10.6), pt(15.4, 6.8), paint)
      ..drawLine(pt(8.6, 13.4), pt(15.4, 17.2), paint);
  }

  @override
  bool shouldRepaint(_SharePainter oldDelegate) => oldDelegate.color != color;
}

/// Three filled (not stroked) dots — `fill:currentColor` — circles at
/// `cx12, cy in {5,12,19}, r1.7`. 24x24 viewBox.
class _OverflowPainter extends CustomPainter {
  const _OverflowPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final double s = size.width / 24;
    final double r = 1.7 * s;
    for (final double cy in <double>[5, 12, 19]) {
      canvas.drawCircle(Offset(12 * s, cy * s), r, paint);
    }
  }

  @override
  bool shouldRepaint(_OverflowPainter oldDelegate) => oldDelegate.color != color;
}
