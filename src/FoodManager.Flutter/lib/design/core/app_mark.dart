import 'package:flutter/widgets.dart';

/// The app icon (shopping bag + carrot) as an in-app brand mark — the badge
/// beside the "FOOD MANAGER" eyebrow in page headers and the identity cards
/// in Settings/About.
///
/// `assets/icon/app_mark.png` is rendered from the launcher icon source by
/// `tools/icon/generate_icons.py`, so it always matches the home-screen icon.
class FmAppMark extends StatelessWidget {
  const FmAppMark({super.key, this.size = 32});

  static const String asset = 'assets/icon/app_mark.png';

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Food Manager',
      image: true,
      child: ClipRRect(
        // Same corner ratio as the launcher icon (8px at 32px).
        borderRadius: BorderRadius.circular(size / 4),
        child: Image.asset(asset, width: size, height: size, fit: BoxFit.cover, excludeFromSemantics: true),
      ),
    );
  }
}
