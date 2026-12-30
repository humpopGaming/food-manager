import 'dart:async';

import 'package:flutter/material.dart';

import '../design/design.dart';
import '../services/directions_fetcher.dart';
import '../services/recipe_directions_parser.dart';

/// "Show directions" on a recipe page. Tapping fetches the method from the source page, shows it
/// numbered with the site's name and a note that it belongs to the site, and forgets it when the
/// page closes. Nothing is fetched until the user asks, and nothing is stored.
class RecipeDirectionsSection extends StatefulWidget {
  const RecipeDirectionsSection({
    required this.sourceUrl,
    required this.siteName,
    required this.fetcher,
    required this.originalServings,
    required this.isScaled,
    super.key,
  });

  final Uri sourceUrl;
  final String siteName;
  final DirectionsFetcher fetcher;
  final int originalServings;

  /// Whether the ingredient amounts above are scaled, in which case amounts quoted in the
  /// directions (written for the original recipe) no longer match them, and the section says so.
  final bool isScaled;

  @override
  State<RecipeDirectionsSection> createState() => _RecipeDirectionsSectionState();
}

enum _Phase { idle, loading, found, failed }

class _RecipeDirectionsSectionState extends State<RecipeDirectionsSection> {
  _Phase _phase = _Phase.idle;
  List<DirectionStep> _steps = const <DirectionStep>[];
  DirectionsFailure? _failure;

  Future<void> _load() async {
    setState(() => _phase = _Phase.loading);
    final DirectionsResult result = await widget.fetcher.fetch(widget.sourceUrl);
    if (!mounted) return;
    setState(() {
      if (result.steps != null) {
        _steps = result.steps!;
        _phase = _Phase.found;
      } else {
        _failure = result.failure;
        _phase = _Phase.failed;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    switch (_phase) {
      case _Phase.idle:
        return SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            key: const Key('recipe-directions-show'),
            onPressed: () => unawaited(_load()),
            icon: const Icon(Icons.format_list_numbered, size: 18),
            label: const Text('Show directions'),
          ),
        );
      case _Phase.loading:
        return Row(
          key: const Key('recipe-directions-loading'),
          children: <Widget>[
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Getting the directions from ${widget.siteName}…',
                style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
              ),
            ),
          ],
        );
      case _Phase.failed:
        return _failed(colors);
      case _Phase.found:
        return _found(colors);
    }
  }

  Widget _failed(FmColorScheme colors) {
    final bool retryable = _failure == DirectionsFailure.unavailable;
    final String message = switch (_failure) {
      DirectionsFailure.unavailable => "Couldn't load the directions. Check your connection and try again.",
      DirectionsFailure.blocked => "${widget.siteName} doesn't allow us to show its directions here. "
          'You can read them on the site.',
      _ => "We couldn't find the directions on that page. You can read the recipe on ${widget.siteName}.",
    };
    return Container(
      key: const Key('recipe-directions-error'),
      width: double.infinity,
      padding: context.fmDense(const EdgeInsets.all(12)),
      decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(message, style: TextStyle(fontSize: 14, color: colors.onSurface, height: 1.4)),
          if (retryable)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('recipe-directions-retry'),
                onPressed: () => unawaited(_load()),
                child: const Text('Try again'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _found(FmColorScheme colors) {
    int number = 0;
    return Container(
      key: const Key('recipe-directions'),
      width: double.infinity,
      padding: context.fmDense(const EdgeInsets.all(16)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: FmShadow.card,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Directions', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: colors.onSurface)),
          const SizedBox(height: 4),
          Text(
            'From ${widget.siteName}, shown here at your request. They belong to the site: '
            'use the link above for photos and notes.',
            key: const Key('recipe-directions-credit'),
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant, height: 1.4),
          ),
          if (widget.isScaled)
            Padding(
              padding: context.fmDense(const EdgeInsets.only(top: 8)),
              child: Text(
                'Amounts in these directions are for the original recipe (serves ${widget.originalServings}).',
                key: const Key('recipe-directions-amounts-note'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.onSurface, height: 1.4),
              ),
            ),
          SizedBox(height: context.fmSpace(12)),
          for (final DirectionStep step in _steps)
            if (step.heading)
              Padding(
                padding: context.fmDense(const EdgeInsets.only(top: 8, bottom: 6)),
                child: Text(
                  step.text,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: colors.onSurface),
                ),
              )
            else
              _stepRow(colors, ++number, step.text),
        ],
      ),
    );
  }

  Widget _stepRow(FmColorScheme colors, int number, String text) {
    return Padding(
      key: Key('recipe-directions-step-$number'),
      padding: context.fmDense(const EdgeInsets.symmetric(vertical: 6)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 28,
            child: Text(
              '$number',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: colors.primary),
            ),
          ),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 15, color: colors.onSurface, height: 1.45)),
          ),
        ],
      ),
    );
  }
}
