import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/guided_tour_service.dart';

/// Draws the guided tour over the whole app (it sits above the Navigator, via `MaterialApp.builder`):
/// the screen darkened except for a spotlight on the step's part of the app, and a card with
/// "Step N of M", what that part does, Skip tour and Next. Taps never reach the app underneath
/// while the tour shows. A step whose part isn't on screen shows its card without a spotlight.
class GuidedTourLayer extends StatefulWidget {
  const GuidedTourLayer({required this.tour, required this.child, super.key});

  final GuidedTourService tour;
  final Widget child;

  @override
  State<GuidedTourLayer> createState() => _GuidedTourLayerState();
}

class _GuidedTourLayerState extends State<GuidedTourLayer> {
  Rect? _spot;
  bool _watching = false;

  /// Shown for a few seconds after a tap on the app itself, which the tour holds still.
  bool _paused = false;
  Timer? _pausedTimer;

  void _onBlockedTap() {
    _pausedTimer?.cancel();
    setState(() => _paused = true);
    _pausedTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _paused = false);
    });
  }

  @override
  void initState() {
    super.initState();
    widget.tour.current.addListener(_onStep);
    _onStep();
  }

  @override
  void dispose() {
    widget.tour.current.removeListener(_onStep);
    _pausedTimer?.cancel();
    super.dispose();
  }

  void _onStep() {
    if (!mounted) return;
    _pausedTimer?.cancel();
    setState(() {
      _spot = _findSpot();
      _paused = false;
    });
    _watch();
  }

  // The highlighted part can move or appear later (a list opening, a scroll), so it is measured
  // again after every frame while the tour runs. This never asks for frames of its own, so an
  // idle screen stays idle.
  void _watch() {
    if (_watching || !widget.tour.isRunning) return;
    _watching = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      if (!mounted || !widget.tour.isRunning) return;
      final Rect? spot = _findSpot();
      if (spot != _spot) setState(() => _spot = spot);
      _watch();
    });
  }

  Rect? _findSpot() {
    final TourStep? step = widget.tour.current.value;
    if (step == null) return null;
    final RenderObject? target = widget.tour.keyFor(step.target).currentContext?.findRenderObject();
    final RenderObject? self = context.findRenderObject();
    if (target is! RenderBox || self is! RenderBox || !target.attached || !target.hasSize || !self.hasSize) {
      return null;
    }
    final Offset topLeft = target.localToGlobal(Offset.zero, ancestor: self);
    return topLeft & target.size;
  }

  @override
  Widget build(BuildContext context) {
    final TourStep? step = widget.tour.current.value;
    return Stack(
      children: <Widget>[
        widget.child,
        if (step != null)
          Positioned.fill(
            child: Theme(
              data: FmAppTheme.of(Theme.of(context).brightness),
              child: _TourOverlay(
                step: step,
                stepNumber: widget.tour.stepNumber,
                stepCount: widget.tour.stepCount,
                spot: _spot,
                paused: _paused,
                onBlockedTap: _onBlockedTap,
                onNext: widget.tour.next,
                onBack: widget.tour.back,
                onSkip: widget.tour.skip,
              ),
            ),
          ),
      ],
    );
  }
}

class _TourOverlay extends StatelessWidget {
  const _TourOverlay({
    required this.step,
    required this.stepNumber,
    required this.stepCount,
    required this.spot,
    required this.paused,
    required this.onBlockedTap,
    required this.onNext,
    required this.onBack,
    required this.onSkip,
  });

  final TourStep step;
  final int stepNumber;
  final int stepCount;
  final Rect? spot;
  final bool paused;
  final VoidCallback onBlockedTap;
  final VoidCallback onNext;
  final VoidCallback onBack;
  final VoidCallback onSkip;

  static const double _gap = 12;

  /// Below this much space beside the spotlight, the card goes over it instead.
  static const double _minCardRoom = 220;

  @override
  Widget build(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final Size size = box.biggest;
        final Rect? hole = spot?.inflate(6).intersect(Offset.zero & size);
        final Widget card = _card(context);
        Widget placed;
        if (hole == null || hole.isEmpty) {
          placed = Positioned(
            left: 16,
            right: 16,
            top: safe.top + _gap,
            bottom: safe.bottom + _gap,
            child: Center(child: SingleChildScrollView(child: card)),
          );
        } else {
          final double below = size.height - hole.bottom - safe.bottom - _gap * 2;
          final double above = hole.top - safe.top - _gap * 2;
          placed = below < _minCardRoom && above < _minCardRoom
              // A big part (the whole list) leaves no room beside it: the card sits over its foot.
              ? Positioned(
                  left: 16,
                  right: 16,
                  bottom: safe.bottom + _gap * 2,
                  child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: size.height - safe.vertical - _gap * 4),
                      child: SingleChildScrollView(child: card)),
                )
              : below >= above
                  ? Positioned(
                      left: 16,
                      right: 16,
                      top: hole.bottom + _gap,
                      child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: below.clamp(0, size.height)),
                          child: SingleChildScrollView(child: card)),
                    )
                  : Positioned(
                      left: 16,
                      right: 16,
                      bottom: size.height - hole.top + _gap,
                      child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: above.clamp(0, size.height)),
                          child: SingleChildScrollView(reverse: true, child: card)),
                    );
        }
        return Stack(
          children: <Widget>[
            // Swallows every tap: the tour is read and moved on with its own buttons.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onBlockedTap,
                child: CustomPaint(painter: _ScrimPainter(hole: hole, color: const Color(0xA6000000))),
              ),
            ),
            if (hole != null && !hole.isEmpty)
              Positioned.fromRect(
                rect: hole,
                child: IgnorePointer(
                  child: Container(
                    key: const Key('guided-tour-spotlight'),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 2),
                      borderRadius: BorderRadius.circular(FmRadius.card),
                    ),
                  ),
                ),
              ),
            placed,
          ],
        );
      },
    );
  }

  Widget _card(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool last = stepNumber == stepCount;
    return Semantics(
      liveRegion: true,
      child: Material(
        key: const Key('guided-tour-card'),
        color: colors.surfaceContainerLowest,
        elevation: 6,
        shadowColor: const Color(0x3322201C),
        borderRadius: BorderRadius.circular(FmRadius.cardOuter),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Row(
                  children: <Widget>[
                    Text('Step $stepNumber of $stepCount',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.3, color: colors.primary)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: stepNumber / stepCount,
                            minHeight: 4,
                            color: colors.primary,
                            backgroundColor: colors.outlineVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(step.title,
                  style: TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800, color: colors.textHi)),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(step.body, style: TextStyle(fontSize: 15, height: 1.4, color: colors.onSurfaceVariant)),
              ),
              if (paused)
                Padding(
                  key: const Key('guided-tour-paused'),
                  padding: const EdgeInsets.only(top: 10, right: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Icon(Icons.pause_circle_outline, size: 18, color: colors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'The app is paused during the tour. Tap Next to carry on, or Skip tour to use it.',
                          style: TextStyle(fontSize: 13, height: 1.35, color: colors.onSurface),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              // Full width so Next sits at the right; still wraps under very large text.
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: <Widget>[
                    TextButton(
                      key: const Key('guided-tour-skip'),
                      onPressed: onSkip,
                      child: Text('Skip tour', style: TextStyle(color: colors.onSurfaceVariant)),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (stepNumber > 1)
                          TextButton(
                            key: const Key('guided-tour-back'),
                            onPressed: onBack,
                            child: Text('Back', style: TextStyle(color: colors.onSurface)),
                          ),
                        const SizedBox(width: 4),
                        FilledButton(
                          key: const Key('guided-tour-next'),
                          onPressed: onNext,
                          child: Text(last ? 'Finish' : 'Next'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The dark wash over everything but the spotlight.
class _ScrimPainter extends CustomPainter {
  _ScrimPainter({required this.hole, required this.color});

  final Rect? hole;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Path wash = Path()..addRect(Offset.zero & size);
    final Rect? h = hole;
    final Path path = h == null || h.isEmpty
        ? wash
        : Path.combine(
            PathOperation.difference,
            wash,
            Path()..addRRect(RRect.fromRectAndRadius(h, const Radius.circular(FmRadius.card))),
          );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.hole != hole || old.color != color;
}
