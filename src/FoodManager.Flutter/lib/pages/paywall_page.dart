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
  const PaywallPage({required this.entitlement, super.key});

  final EntitlementService entitlement;

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage> {
  final PageController _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final bool? premium = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
          builder: (_) => PaywallTrialPage(entitlement: widget.entitlement)),
    );
    if (premium == true && mounted) Navigator.of(context).pop(true);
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
    final PaywallOffer offer = widget.entitlement.offer;
    return Theme(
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
                        IconButton(
                          tooltip: 'Close',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: Icon(Icons.close, color: colors.onSurface),
                        ),
                      ],
                    ),
                  ),
                  _Dots(
                      count: paywallSlides.length,
                      index: _page,
                      colors: colors),
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: paywallSlides.length,
                      onPageChanged: (int i) => setState(() => _page = i),
                      itemBuilder: (BuildContext context, int i) => _Slide(
                          slide: paywallSlides[i],
                          icon: _iconFor(paywallSlides[i].feature),
                          colors: colors),
                    ),
                  ),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLowest,
                      borderRadius:
                          const BorderRadius.vertical(top: Radius.circular(24)),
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
                        Text(
                            'Start your ${offer.trialDays}-day free trial, cancel any time.',
                            style: TextStyle(
                                fontSize: 13, color: colors.onSurfaceVariant)),
                        const SizedBox(height: 4),
                        Text.rich(
                          TextSpan(
                            style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: colors.textHi),
                            children: <InlineSpan>[
                              TextSpan(text: '${offer.yearlyPrice} a year'),
                              TextSpan(
                                text: '   ${offer.monthlyEquivalent} a month',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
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
                                  fontSize: 11, color: colors.textMuted)),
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
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.index, required this.colors});

  final int count;
  final int index;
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
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == index ? 22 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: i == index ? colors.primary : colors.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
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
