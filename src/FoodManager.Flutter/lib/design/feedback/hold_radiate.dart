import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../tokens/colors.dart';

/// A ring that grows from where the finger is, filling the widget, and runs [onTriggered] when it
/// has filled. Lifting the finger early, or moving it more than [cancelSlop], cancels it and the
/// ring fades away. It is the "keep holding to edit" gesture for list rows, cards and recipes.
///
/// It listens to raw pointer events rather than competing in the gesture arena, so a tap, a
/// scroll or a drag on the same widget behaves exactly as it did without it.
class FmHoldRadiate extends StatefulWidget {
  const FmHoldRadiate({
    required this.child,
    required this.onTriggered,
    this.shouldStart,
    this.vetoZone,
    this.onStarted,
    this.borderRadius = BorderRadius.zero,
    this.enabled = true,
    super.key,
  });

  final Widget child;
  final VoidCallback onTriggered;

  /// Return false to ignore a press (for example one that lands on a checkbox). Receives the
  /// press position in this widget's own coordinates.
  final bool Function(Offset local)? shouldStart;

  /// A region (in this widget's coordinates, from its size) where presses never start a hold, e.g.
  /// a drag handle that has its own long-press.
  final Rect Function(Size size)? vetoZone;

  /// Called when a press is accepted and the ring begins.
  final VoidCallback? onStarted;

  /// The shape the ring is clipped to; match the card it sits on.
  final BorderRadius borderRadius;
  final bool enabled;

  /// How long the finger must stay put, from touching down. Must stay above Flutter's
  /// long-press + press time (~600 ms), when hold-then-move reorder drags begin; a shorter
  /// hold would fire the edit before a reorder drag can start (reorder tests pin this).
  static const Duration holdDuration = Duration(milliseconds: 700);

  /// A quick tap or the start of a scroll shows nothing; the ring appears after this.
  static const Duration showAfter = Duration(milliseconds: 120);

  /// How far (logical pixels) the finger may wander before it counts as a drag or scroll.
  static const double cancelSlop = 10;

  @override
  State<FmHoldRadiate> createState() => FmHoldRadiateState();
}

/// What is drawn right now; exposed so tests can check the ring grows from the press.
class FmHoldRadiateRing {
  const FmHoldRadiateRing({required this.centre, required this.radius, required this.opacity});
  final Offset centre;
  final double radius;
  final double opacity;
}

@visibleForTesting
class FmHoldRadiateState extends State<FmHoldRadiate> with TickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: FmHoldRadiate.holdDuration);
  // The trigger is a plain timer, not the animation's end, so it fires on time even if frames
  // are dropped; the animation only draws the ring.
  Timer? _holdTimer;

  int? _pointer;
  Offset _origin = Offset.zero;
  bool _fired = false;
  // 1 while the ring is held, easing to 0 once released, cancelled or fired.
  double _fade = 1;
  late final AnimationController _fadeController =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 180))
        ..addListener(() => _fade = 1 - _fadeController.value);

  /// The ring as drawn right now, or null when none shows.
  FmHoldRadiateRing? get ring => ringFor(context.size);

  FmHoldRadiateRing? ringFor(Size? size) {
    if (size == null || _pointer == null && _fade <= 0) return null;
    final double elapsedMs = _controller.value * FmHoldRadiate.holdDuration.inMilliseconds;
    final double showMs = FmHoldRadiate.showAfter.inMilliseconds.toDouble();
    if (elapsedMs < showMs) return null;
    final double t = ((elapsedMs - showMs) / (FmHoldRadiate.holdDuration.inMilliseconds - showMs)).clamp(0.0, 1.0);
    if (_pointer == null && !_fadeController.isAnimating) return null;
    final double reach = <double>[
      (_origin - Offset.zero).distance,
      (_origin - Offset(size.width, 0)).distance,
      (_origin - Offset(0, size.height)).distance,
      (_origin - Offset(size.width, size.height)).distance,
    ].reduce(math.max);
    final bool reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final double eased = Curves.easeOutCubic.transform(t);
    return FmHoldRadiateRing(
      centre: _origin,
      radius: reduceMotion ? reach : reach * eased,
      opacity: _fade * (reduceMotion ? t : 1),
    );
  }

  void _complete() {
    if (_pointer == null || _fired) return;
    _fired = true;
    HapticFeedback.mediumImpact();
    _release();
    widget.onTriggered();
  }

  void _release() {
    _pointer = null;
    _holdTimer?.cancel();
    _holdTimer = null;
    _controller.stop();
    // Let the ring fade where it is, then rewind the clock for the next press.
    _fadeController.forward(from: 0).whenComplete(() {
      if (!mounted || _pointer != null) return;
      _controller.value = 0;
      _fade = 1;
      setState(() {});
    });
    setState(() {});
  }

  void _down(PointerDownEvent event) {
    if (!widget.enabled || _pointer != null) return;
    if (widget.shouldStart != null && !widget.shouldStart!(event.localPosition)) return;
    final Size? size = context.size;
    if (size != null && widget.vetoZone?.call(size).contains(event.localPosition) == true) return;
    _pointer = event.pointer;
    _origin = event.localPosition;
    _fired = false;
    _fadeController.stop();
    _fade = 1;
    _controller.forward(from: 0);
    _holdTimer = Timer(FmHoldRadiate.holdDuration, _complete);
    widget.onStarted?.call();
    setState(() {});
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if ((event.localPosition - _origin).distance > FmHoldRadiate.cancelSlop) _release();
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _release();
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _controller.dispose();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color colour = context.fmColors.green;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      // Constant structure whether or not a ring shows, so a gesture in the child is never
      // rebuilt mid-press. The painter works out the ring at paint time, when the size is known.
      child: CustomPaint(
        foregroundPainter: _RingPainter(
          this,
          colour,
          widget.borderRadius,
          Listenable.merge(<Listenable>[_controller, _fadeController]),
        ),
        child: widget.child,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.owner, this.colour, this.borderRadius, Listenable repaint) : super(repaint: repaint);

  final FmHoldRadiateState owner;
  final Color colour;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final FmHoldRadiateRing? r = owner.ringFor(size);
    if (r == null || r.opacity <= 0) return;
    canvas.save();
    canvas.clipRRect(borderRadius.toRRect(Offset.zero & size));
    final double growth = size.longestSide == 0 ? 0 : r.radius / size.longestSide;
    canvas.drawCircle(
      r.centre,
      r.radius,
      Paint()..color = colour.withValues(alpha: (0.10 + 0.14 * growth.clamp(0.0, 1.0)) * r.opacity),
    );
    canvas.drawCircle(
      r.centre,
      r.radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = colour.withValues(alpha: 0.45 * r.opacity),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.colour != colour || old.borderRadius != borderRadius;
}
