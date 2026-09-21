// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `components/feedback/Toast.
// {jsx,prompt.md}` cross-checked against `Food Manager.dc.html`'s live
// `<!-- TOAST -->` block (lines 314-328) and its `showToast`/`handleToast`
// handlers (lines ~1022-1053, 1865-1901). Full extraction at
// `specs/008-design-system-component-library/extractions/
// ToastNotifications.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Only THREE kinds exist in the prototype — `undo`, `info`, and the
//   AI-categorization kind the prototype's own code calls `added` — no
//   `error` kind was found anywhere (grepped the whole file); the task
//   inventory's "error" is flagged as wording-only, not real prototype
//   behavior, and is NOT implemented (`ToastNotifications.md` §0).
// - Action label is derived from `kind`, not a free parameter: `undo` always
//   shows "Undo", `added` always shows "AI", `info` never shows an action —
//   matching the prototype's own hard-coded per-kind action text.
// - `onTap` is only meaningful for `kind: undo` (matches the prototype's
//   `cursor:pointer` vs `cursor:default` split — `info`/`added` toasts are
//   presented as non-interactive rather than porting the shared click
//   -handler's incidental early-dismiss side effect for those kinds, see
//   `ToastNotifications.md` §3).
// - Icon/text color on the solid-green `undo` background uses
//   `colors.textOnAccent` (2026-08-15: not `colors.checkGlyph` — that
//   token is correctly tuned for icon-scale content, which only needs
//   3:1, but this is running TEXT, which needs WCAG's stricter 4.5:1
//   small-text bar; `checkGlyph`'s light-theme value measured ~3.97:1
//   against light-theme `colors.green` and failed it, same bug the
//   `FmChip` selected-state critic review caught — see
//   `ToastNotifications.md` §9 and `FmColorScheme.textOnAccent`'s doc
//   comment).
// - `FmToastHost`/`FmToastController` present the toast INLINE within the
//   caller's own layout (matching the prototype's own inline `<!-- TOAST
//   -->` slot and both pre-existing ad hoc page implementations this
//   migrates), not as a floating `OverlayEntry`/`SnackBar`.
// - The countdown bar's drain duration is the SAME `Duration` driving the
//   `undo` dismiss timer (`FmMotion.toastUndoDismiss`), so they cannot
//   drift apart.
// - No exit animation: the prototype defines none (no matching CSS
//   transition/keyframe for toast removal) — a toast is removed from the
//   tree the instant it's dismissed, same precedent as `FmConfirmDialog`'s
//   "no exit motion" call.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// The three real toast kinds this prototype produces — see this file's
/// header and `ToastNotifications.md` §0 for why there is no `error` kind.
enum FmToastKind {
  /// Solid green, checkmark-in-circle icon, "Undo" action, 4000ms
  /// auto-dismiss with a draining countdown bar. Fired on item/list delete.
  undo,

  /// Dark card, plain checkmark icon, no action, no bar, 2600ms
  /// auto-dismiss. Generic informational notice (list left/duplicated/
  /// joined, category moved, etc.).
  info,

  /// Dark card, sparkle icon, "AI" action, no bar, 2600ms auto-dismiss.
  /// Fired when an added item is auto-sorted into a category.
  added,
}

/// One toast to present, handed to [FmToastController.show]. [onUndo] is
/// only ever invoked for [FmToastKind.undo] (see this file's header).
@immutable
class FmToastSpec {
  const FmToastSpec.undo({required this.text, required this.onUndo})
      : kind = FmToastKind.undo;

  const FmToastSpec.info(this.text)
      : kind = FmToastKind.info,
        onUndo = null;

  const FmToastSpec.added(this.text)
      : kind = FmToastKind.added,
        onUndo = null;

  final FmToastKind kind;
  final String text;
  final VoidCallback? onUndo;
}

/// Pure presentational toast card — anatomy from `components/feedback/
/// Toast.jsx` cross-checked against the live prototype (see file header).
/// Use [FmToastHost] to drive its auto-dismiss timer/countdown bar/entrance
/// motion from app state; construct this directly only for a static demo
/// (e.g. a Widgetbook use-case) or a test.
class FmToast extends StatelessWidget {
  const FmToast({
    required this.kind,
    required this.text,
    this.onTap,
    this.progress,
    super.key,
  });

  final FmToastKind kind;
  final String text;

  /// Only wired by [FmToastHost] for [FmToastKind.undo] — see file header.
  final VoidCallback? onTap;

  /// Remaining fraction (`1` = just shown, `0` = about to dismiss) of the
  /// countdown bar. Only rendered for [FmToastKind.undo]; ignored otherwise.
  final double? progress;

  String? get _actionLabel {
    switch (kind) {
      case FmToastKind.undo:
        return 'Undo';
      case FmToastKind.added:
        return 'AI';
      case FmToastKind.info:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool isUndo = kind == FmToastKind.undo;
    final Color foreground = isUndo ? colors.textOnAccent : colors.textPrimary;
    final String? actionLabel = _actionLabel;

    final Widget card = Container(
      key: const Key('fm-toast'),
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        // greenFill, not green: this fill carries `textOnAccent` (black)
        // text on top and needs the lighter of the app's two greens to
        // clear WCAG AA 4.5:1 — see FmColorScheme.greenFill's doc comment.
        color: isUndo ? colors.greenFill : colors.surfaceCard,
        border: isUndo ? null : Border.all(color: colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: FmSpacing.toastPadX,
              vertical: FmSpacing.toastPadY,
            ),
            child: Row(
              children: <Widget>[
                _FmToastIcon(kind: kind, color: isUndo ? foreground : colors.green),
                const SizedBox(width: FmSpacing.toastIconTextGap),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 14,
                      fontWeight: isUndo ? FontWeight.w600 : FontWeight.w500,
                      color: foreground,
                    ),
                  ),
                ),
                if (actionLabel != null) ...<Widget>[
                  const SizedBox(width: FmSpacing.toastActionGap),
                  Text(
                    actionLabel.toUpperCase(),
                    style: isUndo
                        ? TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: foreground,
                          )
                        : TextStyle(
                            fontFamily: FmTypography.numberFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: colors.green,
                          ),
                  ),
                ],
              ],
            ),
          ),
          if (isUndo)
            SizedBox(
              key: const Key('fm-toast-bar'),
              height: FmSpacing.toastBarHeight,
              child: Stack(
                children: <Widget>[
                  Container(color: foreground.withValues(alpha: 0.18)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: (progress ?? 1).clamp(0, 1),
                      child: Container(color: foreground),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    if (onTap == null) {
      return card;
    }
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: card,
    );
  }
}

class _FmToastIcon extends StatelessWidget {
  const _FmToastIcon({required this.kind, required this.color});

  final FmToastKind kind;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final double size = kind == FmToastKind.undo
        ? FmSpacing.toastIconSizeUndo
        : FmSpacing.toastIconSizeOther;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: switch (kind) {
          FmToastKind.undo => _UndoIconPainter(color: color),
          FmToastKind.info => _CheckIconPainter(color: color),
          FmToastKind.added => _SparkleIconPainter(color: color),
        },
      ),
    );
  }
}

/// `M20 6L9 17l-5-5` (24x24 viewBox) — the `info`-kind checkmark.
class _CheckIconPainter extends CustomPainter {
  const _CheckIconPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Path path = Path()
      ..moveTo(size.width * (20 / 24), size.height * (6 / 24))
      ..lineTo(size.width * (9 / 24), size.height * (17 / 24))
      ..lineTo(size.width * (4 / 24), size.height * (12 / 24));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_CheckIconPainter oldDelegate) => oldDelegate.color != color;
}

/// `M3 7v6h6` + `M3.5 13a9 9 0 1 0 2.6-6.4L3 9` (24x24 viewBox) — the
/// `undo`-kind checkmark-in-circle-arrow icon.
class _UndoIconPainter extends CustomPainter {
  const _UndoIconPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    double dx(double v) => size.width * (v / 24);
    double dy(double v) => size.height * (v / 24);

    final Path corner = Path()
      ..moveTo(dx(3), dy(7))
      ..lineTo(dx(3), dy(13))
      ..lineTo(dx(9), dy(13));
    canvas.drawPath(corner, paint);

    final Rect arcRect = Rect.fromCircle(
      center: Offset(dx(12.5), dy(13)),
      radius: dx(9) - dx(3.5),
    );
    canvas.drawArc(arcRect, -2.0, 5.4, false, paint);
  }

  @override
  bool shouldRepaint(_UndoIconPainter oldDelegate) => oldDelegate.color != color;
}

/// `M12 2l1.6 6.4L20 10l-6.4 1.6L12 18l-1.6-6.4L4 10l6.4-1.6z` (24x24
/// viewBox, filled) — the `added`-kind sparkle/AI icon.
class _SparkleIconPainter extends CustomPainter {
  const _SparkleIconPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    double dx(double v) => size.width * (v / 24);
    double dy(double v) => size.height * (v / 24);

    final Path path = Path()
      ..moveTo(dx(12), dy(2))
      ..lineTo(dx(13.6), dy(8.4))
      ..lineTo(dx(20), dy(10))
      ..lineTo(dx(13.6), dy(11.6))
      ..lineTo(dx(12), dy(18))
      ..lineTo(dx(10.4), dy(11.6))
      ..lineTo(dx(4), dy(10))
      ..lineTo(dx(10.4), dy(8.4))
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_SparkleIconPainter oldDelegate) => oldDelegate.color != color;
}

/// Holds at most one [FmToastSpec] at a time — a new [show] call
/// unconditionally replaces whatever's currently showing and resets its
/// dismiss timer, matching the prototype's own `showToast` (`clearTimeout`
/// then a fresh `setTimeout`, `Food Manager.dc.html` line 1022-1027). Not a
/// queue: this is a faithful port of the prototype's single-slot model, not
/// an enhancement.
class FmToastController extends ChangeNotifier {
  FmToastSpec? _current;

  /// The toast currently being shown, or `null` if none.
  FmToastSpec? get current => _current;

  Timer? _timer;

  void show(FmToastSpec spec) {
    _timer?.cancel();
    _current = spec;
    notifyListeners();
    final Duration dismissAfter = spec.kind == FmToastKind.undo
        ? FmMotion.toastUndoDismiss
        : FmMotion.toastInfoDismiss;
    _timer = Timer(dismissAfter, dismiss);
  }

  /// Clears the current toast immediately (its own timer fired, or a caller
  /// wants to hide it early) — does NOT invoke [FmToastSpec.onUndo].
  void dismiss() {
    if (_current == null) {
      return;
    }
    _timer?.cancel();
    _timer = null;
    _current = null;
    notifyListeners();
  }

  /// Wired as [FmToast.onTap] by [FmToastHost] — mirrors the prototype's
  /// `handleToast`: performs the undo mutation (if any) then dismisses. A
  /// no-op for any kind other than [FmToastKind.undo] (see file header).
  void handleTap() {
    final FmToastSpec? spec = _current;
    if (spec == null || spec.kind != FmToastKind.undo) {
      return;
    }
    final VoidCallback? onUndo = spec.onUndo;
    dismiss();
    onUndo?.call();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// Drop this directly into a page's `Column` (matching the prototype's own
/// inline `<!-- TOAST -->` slot and this project's two pre-existing ad hoc
/// implementations — see file header) wherever the toast should appear.
/// Renders nothing when [controller] has no current toast.
class FmToastHost extends StatefulWidget {
  const FmToastHost({required this.controller, super.key});

  final FmToastController controller;

  @override
  State<FmToastHost> createState() => _FmToastHostState();
}

class _FmToastHostState extends State<FmToastHost>
    with TickerProviderStateMixin {
  // Created eagerly in initState() below (not as `late final` field
  // initializers) so both always exist by the time dispose() runs — a host
  // that never actually shows a toast would otherwise lazily create (and
  // immediately need to dispose) a ticker on an already-deactivating
  // widget, which throws ("Looking up a deactivated widget's ancestor is
  // unsafe"). Same precedent as `shopping_list_page.dart`'s
  // `_undoCountdownController`.
  late final AnimationController _bar;
  late final AnimationController _enter;
  late final Animation<Offset> _slide;

  FmToastSpec? _lastSpec;

  @override
  void initState() {
    super.initState();
    _bar = AnimationController(vsync: this, duration: FmMotion.toastUndoDismiss);
    _enter = AnimationController(vsync: this, duration: FmMotion.toastEnter);
    _slide = Tween<Offset>(
      begin: const Offset(0, 1.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _enter, curve: FmMotion.toastEnterCurve));
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant FmToastHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _onControllerChanged() {
    final FmToastSpec? spec = widget.controller.current;
    final bool isNewToast = spec != null && spec != _lastSpec;
    _lastSpec = spec;
    if (isNewToast) {
      _enter
        ..value = 0
        ..forward();
      if (spec.kind == FmToastKind.undo) {
        _bar
          ..value = 0
          ..forward();
      } else {
        _bar.stop();
      }
    } else if (spec == null) {
      _bar.stop();
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _bar.dispose();
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final FmToastSpec? spec = widget.controller.current;
    if (spec == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FmSpacing.toastSlotPadX,
        0,
        FmSpacing.toastSlotPadX,
        FmSpacing.toastSlotPadBottom,
      ),
      child: SlideTransition(
        position: _slide,
        child: AnimatedBuilder(
          animation: _bar,
          builder: (BuildContext context, Widget? _) => FmToast(
            kind: spec.kind,
            text: spec.text,
            progress: spec.kind == FmToastKind.undo ? (1 - _bar.value) : null,
            onTap: spec.kind == FmToastKind.undo
                ? widget.controller.handleTap
                : null,
          ),
        ),
      ),
    );
  }
}
