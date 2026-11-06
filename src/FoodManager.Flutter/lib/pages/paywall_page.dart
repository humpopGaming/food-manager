import 'package:flutter/material.dart';

import '../design/core/app_mark.dart';
import '../design/design.dart';
import '../services/entitlement_service.dart';
import 'paywall_slides.dart';
import 'paywall_trial_page.dart';

/// The paywall: a carousel with one slide per paid feature, each selling its benefit over real
/// screenshots, and a docked price card. Continue opens [PaywallTrialPage], the one place a user
/// can pay. Pops with `true` once premium is active, `null` when the user just closes it.
class PaywallPage extends StatefulWidget {
  const PaywallPage({
    required this.entitlement,
    this.autoRotate = true,
    this.initialFeature,
    this.embedded = false,
    super.key,
  });

  final EntitlementService entitlement;

  /// Turn off the endless rotation (tests that wait for the screen to settle need this).
  final bool autoRotate;

  /// The slide to open on, e.g. the Meal Planner slide when reached from the Meal Planner tab.
  final Feature? initialFeature;

  /// Shown as a tab rather than pushed: no close button, and nothing to pop when the trial starts
  /// (the tab swaps itself for the feature as soon as premium is active).
  final bool embedded;

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage>
    with SingleTickerProviderStateMixin {
  /// How long each slide stays before the next one slides in.
  static const Duration _slideTime = Duration(seconds: 2);

  // The carousel is endless: it starts far into an unbounded list of pages (slide = page mod count),
  // so rotating forwards or swiping either way never reaches an end.
  static const int _basePage = 1000 * 5;
  late final int _startPage = _basePage +
      (widget.initialFeature == null
          ? 0
          : paywallSlides
              .indexWhere(
                  (PaywallSlide s) => s.feature == widget.initialFeature)
              .clamp(0, paywallSlides.length));
  late final PageController _pages = PageController(initialPage: _startPage);
  late final AnimationController _fill =
      AnimationController(vsync: this, duration: _slideTime)
        ..addStatusListener(_onFillStatus);
  late int _page = _startPage;
  bool _still = false;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.of(context).disableAnimations || !widget.autoRotate;
    if (_still) {
      _fill.value = 1; // a full bar, nothing moving
    } else if (!_started) {
      _started = true;
      _fill.forward();
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    _pages.dispose();
    super.dispose();
  }

  // Each slide shows for [_slideTime], then the next slides in, for ever.
  void _onFillStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _still) return;
    _pages.animateToPage(_page + 1,
        duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
  }

  void _onPageChanged(int i) {
    setState(() => _page = i);
    if (!_still) _fill.forward(from: 0);
  }

  // A finger held on a slide pauses it, like a story. A swipe keeps it paused until the page has
  // settled (a new page restarts it; a swipe that snaps back resumes it), so lifting the finger
  // never lets the timer race the page that is still moving.
  bool _userScrolling = false;

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _userScrolling = true;
      _hold();
    } else if (n is ScrollEndNotification && _userScrolling) {
      _userScrolling = false;
      _release();
    }
    return false;
  }

  void _hold() {
    if (_fill.isAnimating) _fill.stop();
  }

  void _release() {
    if (!_still && _fill.value < 1) _fill.forward();
  }

  Future<void> _continue() async {
    final bool? premium = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
          builder: (_) => PaywallTrialPage(entitlement: widget.entitlement)),
    );
    if (premium == true && mounted && !widget.embedded)
      Navigator.of(context).pop(true);
  }

  static IconData _iconFor(Feature f) => switch (f) {
        Feature.mealPlanner => Icons.calendar_month,
        Feature.recipes => Icons.menu_book,
        Feature.listPrediction => Icons.auto_awesome,
        Feature.moreIcons => Icons.palette,
        Feature.adFree => Icons.block,
      };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PaywallOffer>(
        valueListenable: widget.entitlement.offerListenable,
        builder: (BuildContext context, PaywallOffer offer, Widget? _) => Theme(
              data: FmAppTheme.of(Theme.of(context).brightness),
              child: Builder(
                builder: (BuildContext context) {
                  final FmColorScheme colors = context.fmColors;
                  return Scaffold(
                    backgroundColor: colors.canvas,
                    body: SafeArea(
                      child: Column(
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                            child: Row(
                              children: <Widget>[
                                const FmAppMark(size: 28),
                                const SizedBox(width: 8),
                                Text('Food Manager',
                                    style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w800,
                                        color: colors.textHi)),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(6)),
                                  child: Text('PREMIUM',
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.6,
                                          color: colors.onPrimary)),
                                ),
                                const Spacer(),
                                if (!widget.embedded)
                                  IconButton(
                                    tooltip: 'Close',
                                    onPressed: () =>
                                        Navigator.of(context).maybePop(),
                                    icon: Icon(Icons.close,
                                        color: colors.onSurface),
                                  )
                                else
                                  const SizedBox(
                                      height:
                                          48), // keeps the header the same height
                              ],
                            ),
                          ),
                          _Dots(
                              count: paywallSlides.length,
                              index: _page % paywallSlides.length,
                              progress: _fill,
                              colors: colors),
                          Expanded(
                            child: Listener(
                              onPointerDown: (_) => _hold(),
                              onPointerUp: (_) =>
                                  _userScrolling ? null : _release(),
                              onPointerCancel: (_) =>
                                  _userScrolling ? null : _release(),
                              child: NotificationListener<ScrollNotification>(
                                onNotification: _onScroll,
                                child: PageView.builder(
                                  controller: _pages,
                                  onPageChanged: _onPageChanged,
                                  itemBuilder: (BuildContext context, int i) =>
                                      _Slide(
                                          slide: paywallSlides[
                                              i % paywallSlides.length],
                                          icon: _iconFor(paywallSlides[
                                                  i % paywallSlides.length]
                                              .feature),
                                          colors: colors),
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(24)),
                              boxShadow: const <BoxShadow>[
                                BoxShadow(
                                    color: Color(0x1422201C),
                                    blurRadius: 24,
                                    offset: Offset(0, -6)),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Center(
                                  child: Text(
                                      offer.hasTrial
                                          ? 'Start your ${offer.trialDays}-day free trial, cancel any time.'
                                          : '${offer.yearlyPrice} a year, cancel any time.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 13,
                                          color: colors.onSurfaceVariant)),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  height: 52,
                                  child: FilledButton(
                                      onPressed: _continue,
                                      child: const Text('Continue')),
                                ),
                                const SizedBox(height: 8),
                                Center(
                                  child: Text(
                                      'Your shopping lists stay free and work offline either way.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: colors.textMuted)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ));
  }
}

class _Dots extends StatelessWidget {
  const _Dots(
      {required this.count,
      required this.index,
      required this.progress,
      required this.colors});

  final int count;
  final int index;
  final Animation<double> progress;
  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${index + 1} of $count',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            for (int i = 0; i < count; i++)
              AnimatedContainer(
                key: Key('paywall-dot-$i'),
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == index ? 18 : 7,
                height: 7,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                    color: colors.outlineVariant,
                    borderRadius: BorderRadius.circular(4)),
                // The current dot stretches and fills like a loading bar over the time the slide stays.
                child: i == index
                    ? AnimatedBuilder(
                        animation: progress,
                        builder: (BuildContext context, Widget? _) => Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            key: const Key('paywall-dot-fill'),
                            widthFactor: progress.value,
                            child: ColoredBox(
                                color: colors.primary,
                                child: const SizedBox.expand()),
                          ),
                        ),
                      )
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({required this.slide, required this.icon, required this.colors});

  final PaywallSlide slide;
  final IconData icon;
  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        // The picture takes what the words leave; the whole slide scrolls if text is scaled up a lot.
        final double pictureHeight = (box.maxHeight * 0.68).clamp(220.0, 560.0);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(slide.title,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 26,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: colors.textHi)),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(slide.subtitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: colors.onSurfaceVariant)),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: pictureHeight,
                  child: FmPhoneFrame(
                    screenshots: slide.screenshots,
                    fallbackIcon: icon,
                    semanticLabel: '${slide.feature.label} screenshot',
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
