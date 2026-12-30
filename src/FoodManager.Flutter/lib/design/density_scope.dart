/// The chosen item size (Settings > List view), made available to every page (issue #171).
library;

import 'package:flutter/material.dart';

import '../services/settings_service.dart';
import 'tokens/spacing.dart';

/// How much of the Comfortable spacing each size keeps. `medium` is 1, so it is the look
/// every page was designed at.
const Map<FmDensity, double> _spacingFactor = <FmDensity, double>{
  FmDensity.tiny: 0.4,
  FmDensity.extraSmall: 0.55,
  FmDensity.small: 0.75,
  FmDensity.medium: 1,
  FmDensity.large: 1.25,
};

class FmDensityScope extends InheritedWidget {
  const FmDensityScope({required this.density, required super.child, super.key});

  final FmDensity density;

  @override
  bool updateShouldNotify(FmDensityScope oldWidget) => density != oldWidget.density;
}

/// Sits above the app's `Navigator`, so pages, sheets and dialogs all follow the setting.
class FmAppDensity extends StatelessWidget {
  const FmAppDensity({required this.size, required this.child, super.key});

  final ValueNotifier<ListItemSize> size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ListItemSize>(
      valueListenable: size,
      builder: (BuildContext context, ListItemSize value, _) => FmDensityScope(
        density: value.density,
        // An ancestor `ListTileTheme` outranks each page's own `Theme`.
        child: ListTileTheme.merge(
          minVerticalPadding: 8 * _spacingFactor[value.density]!,
          minTileHeight: FmSpacing.tapTargetMinAndroid,
          child: child,
        ),
      ),
    );
  }
}

extension FmDensityContext on BuildContext {
  /// A vertical gap or padding given at its Comfortable size, adjusted for the chosen size.
  /// Unchanged where there is no [FmDensityScope].
  double fmSpace(double comfortable) {
    final FmDensity density =
        dependOnInheritedWidgetOfExactType<FmDensityScope>()?.density ?? FmDensity.medium;
    return comfortable * _spacingFactor[density]!;
  }

  /// [insets] with its top and bottom adjusted; side gutters keep pages aligned.
  EdgeInsets fmDense(EdgeInsets insets) =>
      insets.copyWith(top: fmSpace(insets.top), bottom: fmSpace(insets.bottom));
}
