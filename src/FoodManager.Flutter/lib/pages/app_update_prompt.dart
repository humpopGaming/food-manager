import 'package:flutter/material.dart';

import '../design/tokens/colors.dart';
import '../design/tokens/typography.dart';
import '../services/app_update_service.dart';

/// Shows "A new version is ready · Later · Restart" over whatever page is open once
/// [AppUpdateService] has downloaded an update in the background. It stays up until the user picks
/// one: Restart installs the update (Play restarts the app), Later hides it until the next check.
/// Styled as the DESIGN.md toast (text-strong fill, surface text, md radius).
class AppUpdatePrompter {
  AppUpdatePrompter({required this.service, required this.messengerKey});

  final AppUpdateService service;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _showing;

  void start() => service.readyToInstall.addListener(_onChanged);

  void dispose() => service.readyToInstall.removeListener(_onChanged);

  void _onChanged() {
    if (service.readyToInstall.value) {
      _show();
    } else {
      _showing?.close();
      _showing = null;
    }
  }

  void _show() {
    final ScaffoldMessengerState? messenger = messengerKey.currentState;
    if (messenger == null || _showing != null) return;
    final FmColorScheme colors = messenger.context.fmColors;
    final TextStyle buttonStyle = TextStyle(
      fontFamily: FmTypography.bodyFontFamily,
      fontSize: 13,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
      color: colors.surfaceCard,
    );
    Widget button(String label, VoidCallback onPressed) => TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: Text(label.toUpperCase(), style: buttonStyle),
        );

    final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller = messenger.showSnackBar(SnackBar(
      key: const Key('app-update-bar'),
      behavior: SnackBarBehavior.floating,
      backgroundColor: colors.textHi,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      // Stays until the user answers: an update waiting is not something to time out on them.
      duration: const Duration(days: 1),
      dismissDirection: DismissDirection.none,
      content: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              'A new version is ready',
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: colors.surfaceCard,
              ),
            ),
          ),
          button('Later', service.later),
          button('Restart', () => service.installNow()),
        ],
      ),
    ));
    _showing = controller;
    controller.closed.then((_) {
      if (identical(_showing, controller)) _showing = null;
    });
  }
}
