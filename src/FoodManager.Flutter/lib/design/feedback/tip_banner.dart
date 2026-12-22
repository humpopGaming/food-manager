import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';

/// A one-line tip near the top of a page, about a feature the user hasn't tried yet, with a close
/// button. A tip too long for the line scrolls sideways, like a ticker, pausing at the start of
/// each pass; with reduced motion it stays still and ends in "…". Quiet on purpose: a light tint
/// of the one green, never a second accent.
class FmTipBanner extends StatelessWidget {
  const FmTipBanner({required this.text, required this.onClose, super.key});

  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(FmRadius.card),
        ),
        padding: const EdgeInsets.only(left: 12),
        child: Row(
          children: <Widget>[
            Icon(Icons.lightbulb_outline, size: 18, color: colors.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                label: 'Tip: $text',
                excludeSemantics: true,
                child: _Ticker(text: text, style: TextStyle(fontSize: 14, height: 1.2, color: colors.onSurface)),
              ),
            ),
            IconButton(
              key: const Key('tip-close'),
              tooltip: 'Hide tip',
              // 48dp to touch, drawn inside the 40dp line.
              constraints: const BoxConstraints(minWidth: 48, minHeight: 40),
              padding: EdgeInsets.zero,
              onPressed: onClose,
              icon: Icon(Icons.close, size: 18, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of text; scrolls in a loop only when it doesn't fit and motion is allowed.
class _Ticker extends StatefulWidget {
  const _Ticker({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  State<_Ticker> createState() => _TickerState();
}

class _TickerState extends State<_Ticker> with SingleTickerProviderStateMixin {
  static const double _gap = 48;
  static const double _speed = 40; // logical pixels a second
  static const Duration _pause = Duration(milliseconds: 1500);

  late final AnimationController _loop = AnimationController(vsync: this);

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  void _run(double travel) {
    final int scrollMs = (travel / _speed * 1000).round();
    final Duration total = Duration(milliseconds: _pause.inMilliseconds + scrollMs);
    if (_loop.duration != total || !_loop.isAnimating) {
      _loop.duration = total;
      _loop.repeat();
    }
  }

  void _stop() {
    if (_loop.isAnimating) _loop.stop();
    _loop.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final double textWidth = painter.width;
        painter.dispose();
        final bool fits = textWidth <= box.maxWidth;
        final bool still = MediaQuery.of(context).disableAnimations;
        if (fits || still) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _stop();
          });
          return Align(
            alignment: Alignment.centerLeft,
            child: Text(widget.text, style: widget.style, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
          );
        }
        final double travel = textWidth + _gap;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _run(travel);
        });
        final double pauseShare =
            _pause.inMilliseconds / (_pause.inMilliseconds + travel / _speed * 1000);
        final Widget line = Text(widget.text, style: widget.style, maxLines: 1, softWrap: false);
        return ClipRect(
          child: AnimatedBuilder(
            animation: _loop,
            builder: (BuildContext context, Widget? child) {
              final double t = _loop.value <= pauseShare ? 0 : (_loop.value - pauseShare) / (1 - pauseShare);
              return OverflowBox(
                alignment: Alignment.centerLeft,
                maxWidth: double.infinity,
                child: Transform.translate(offset: Offset(-travel * math.min(1, t), 0), child: child),
              );
            },
            // The text twice, so the second copy slides in as the first leaves.
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[line, const SizedBox(width: _gap), ExcludeSemantics(child: line)],
            ),
          ),
        );
      },
    );
  }
}
