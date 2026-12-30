import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../services/app_services.dart';
import '../services/guided_tour_service.dart';

/// Settings → How Food Manager works: take the guided tour again, and turn tips about unused
/// features on or off. Taking the tour closes this page; the tour then moves to My Lists itself.
class HowItWorksPage extends StatelessWidget {
  const HowItWorksPage({required this.services, super.key});

  final AppServices services;

  static Route<void> route(AppServices services) => MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/settings/how-it-works'),
        builder: (_) => HowItWorksPage(services: services),
      );

  void _takeTour(BuildContext context) {
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    unawaited(services.guidedTour.start(TourSource.settings));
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
                  _header(context, colors),
                  Expanded(
                    child: ListView(
                      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 16, 16, 28)),
                      children: <Widget>[
                        _card(colors, children: <Widget>[
                          Text('Take the tour',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
                          const SizedBox(height: 4),
                          Text(
                            'A walk through the main parts of the app, one at a time, on your own lists. '
                            'It takes about a minute.',
                            style: TextStyle(fontSize: 14, height: 1.4, color: colors.onSurfaceVariant),
                          ),
                          SizedBox(height: context.fmSpace(14)),
                          SizedBox(
                            width: double.infinity,
                            height: 48,
                            child: FilledButton(
                              key: const Key('how-it-works-start-tour'),
                              onPressed: () => _takeTour(context),
                              child: const Text('Take the tour'),
                            ),
                          ),
                        ]),
                        SizedBox(height: context.fmSpace(14)),
                        _card(colors, children: <Widget>[
                          ListenableBuilder(
                            listenable: services.featureTips,
                            // Its own Material, so the switch's ink shows on the card's coloured box.
                            builder: (BuildContext context, Widget? _) => Material(
                              type: MaterialType.transparency,
                              child: SwitchListTile(
                                key: const Key('settings-tips-switch'),
                                value: services.featureTips.enabled,
                                onChanged: (bool value) {
                                  HapticFeedback.selectionClick();
                                  unawaited(services.featureTips.setEnabled(value));
                                },
                                activeThumbColor: colors.primary,
                                contentPadding: EdgeInsets.zero,
                                title: Text('Show tips', style: TextStyle(fontSize: 15, color: colors.onSurface)),
                                subtitle: Text(
                                  'A one-line tip at the top of a page about a feature you haven\'t tried yet.',
                                  style: TextStyle(fontSize: 13, color: colors.outline, height: 1.4),
                                ),
                              ),
                            ),
                          ),
                        ]),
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

  Widget _header(BuildContext context, FmColorScheme colors) {
    return Container(
      // Grows with the phone's text size instead of clipping (#154).
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back, color: colors.onSurface),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'How Food Manager works',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(FmColorScheme colors, {required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.cardOuter),
        boxShadow: FmShadow.card,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }
}
