import 'package:flutter/material.dart';

import '../design/core/app_mark.dart';
import '../design/design.dart';
import '../services/settings_service.dart';
import 'analytics_disclosure.dart';
import 'onboarding_slides.dart';

/// The onboarding tour: one slide per main feature ([onboardingSlides]), swiped or tapped through
/// with Next, closed with Skip or Get started. Shown once on first launch ([showFirstLaunchIntro])
/// and replayable from Settings. Needs no network and stores nothing itself.
class OnboardingTourPage extends StatefulWidget {
  const OnboardingTourPage({super.key});

  static Route<void> route() => MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/onboarding'),
        fullscreenDialog: true,
        builder: (_) => const OnboardingTourPage(),
      );

  @override
  State<OnboardingTourPage> createState() => _OnboardingTourPageState();
}

class _OnboardingTourPageState extends State<OnboardingTourPage> {
  final PageController _pages = PageController();
  int _page = 0;

  bool get _isLast => _page == onboardingSlides.length - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _close() => Navigator.of(context).maybePop();

  void _next() {
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion) {
      _pages.jumpToPage(_page + 1);
    } else {
      _pages.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                        const Spacer(),
                        // Kept the same height on the last slide, where Get started replaces it.
                        SizedBox(
                          height: 48,
                          child: _isLast
                              ? null
                              : TextButton(
                                  key: const Key('onboarding-skip'),
                                  onPressed: _close,
                                  child: Text('Skip',
                                      style: TextStyle(fontWeight: FontWeight.w600, color: colors.onSurfaceVariant)),
                                ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PageView.builder(
                      controller: _pages,
                      itemCount: onboardingSlides.length,
                      onPageChanged: (int i) => setState(() => _page = i),
                      itemBuilder: (BuildContext context, int i) =>
                          _Slide(slide: onboardingSlides[i], colors: colors),
                    ),
                  ),
                  _Dots(count: onboardingSlides.length, index: _page, colors: colors),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: _isLast
                          ? FilledButton(
                              key: const Key('onboarding-done'), onPressed: _close, child: const Text('Get started'))
                          : FilledButton(key: const Key('onboarding-next'), onPressed: _next, child: const Text('Next')),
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

class _Slide extends StatelessWidget {
  const _Slide({required this.slide, required this.colors});

  final OnboardingSlide slide;
  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) => SingleChildScrollView(
        // Scrolls only when large text needs more room than the screen has.
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                ExcludeSemantics(
                  child: Container(
                    width: 128,
                    height: 128,
                    decoration: BoxDecoration(color: colors.primary.withValues(alpha: 0.10), shape: BoxShape.circle),
                    child: Icon(slide.icon, size: 60, color: colors.primary),
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  slide.title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 28, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: colors.textHi),
                ),
                const SizedBox(height: 12),
                Text(
                  slide.body,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, height: 1.45, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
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
                width: i == index ? 18 : 7,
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

/// First launch: the onboarding tour (fresh installs only, see [SettingsService.claimOnboardingTour]),
/// then the one-time analytics notice, one after the other so they never stack.
Future<void> showFirstLaunchIntro(GlobalKey<NavigatorState> navigator, SettingsService settings) async {
  if (await settings.claimOnboardingTour()) {
    await navigator.currentState?.push(OnboardingTourPage.route());
  }
  final BuildContext? context = navigator.currentContext;
  if (context != null && context.mounted) {
    await maybeShowAnalyticsDisclosure(context, settings);
  }
}
