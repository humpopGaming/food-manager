import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/google_account.dart';
import '../services/app_services.dart';
import '../services/household_repository.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import 'join_household_sheet.dart';

/// Turns a raw exception from the Google sign-in / `FoodManager.Api` calls
/// into a message a user can act on, without exposing exception internals
/// (socket errors, stack traces) in the UI. The original error is always
/// logged via [debugPrint] first — visible in `flutter run`/`adb logcat` —
/// so debugging doesn't require reproducing the failure with a debugger
/// attached.
String _friendlyAuthErrorMessage(Object error) {
  debugPrint('[Settings/Alexa] $error');
  if (error is SocketException || error is HandshakeException) {
    return "Can't reach the Food Manager server. Check your connection and that the server is running, then try again.";
  }
  if (error is TimeoutException) {
    return 'The Food Manager server took too long to respond. Try again.';
  }
  if (error is HouseholdRequestException) {
    if (error.statusCode == 401 || error.statusCode == 403) {
      return 'Your Google sign-in was not accepted by the server. Try signing in again.';
    }
    return 'The Food Manager server returned an error (${error.statusCode}). Try again later.';
  }
  return 'Something went wrong with Google sign-in. Try again.';
}

/// About/version + the two settings that are actually reachable in the
/// original app: checked-items auto-delete, and list item size. Port of
/// `Views/SettingsPage.xaml` + `SettingsViewModel`.
class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.services, super.key});

  final AppServices services;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _version = '';
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;
  ListItemSize _listItemSize = ListItemSize.medium;
  GoogleAccount? _googleAccount;
  VoiceLinkStatus? _voiceLinkStatus;
  bool _alexaBusy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    final ListItemSize itemSize = await widget.services.settingsService.getListItemSize();
    if (!mounted) {
      return;
    }
    setState(() {
      _version = info.version;
      _autoDeleteMinutes = autoDelete;
      _listItemSize = itemSize;
    });
    await _loadAlexaStatus();
  }

  /// Refreshes the Alexa voice-link status for whichever Google account is
  /// currently signed in. Reflects the sign-in itself in [_googleAccount]
  /// unconditionally — a failure fetching the (optional) voice-link status
  /// from `FoodManager.Api` must not hide a Google sign-in that already
  /// succeeded.
  Future<void> _loadAlexaStatus() async {
    final GoogleAccount? account = widget.services.googleSignInService.currentAccount;
    if (!mounted) {
      return;
    }
    setState(() => _googleAccount = account);
    if (account == null) {
      return;
    }
    VoiceLinkStatus? status;
    try {
      final String? idToken = await widget.services.googleSignInService.idToken();
      if (idToken != null) {
        status = await widget.services.householdRepository.fetchVoiceLinkStatus(idToken);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendlyAuthErrorMessage(e))));
      }
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _voiceLinkStatus = status);
  }

  Future<void> _signIn() async {
    setState(() => _alexaBusy = true);
    try {
      await widget.services.googleSignInService.signIn();
      await _loadAlexaStatus();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendlyAuthErrorMessage(e))));
      }
    } finally {
      if (mounted) {
        setState(() => _alexaBusy = false);
      }
    }
  }

  Future<void> _signOut() async {
    setState(() => _alexaBusy = true);
    await widget.services.googleSignInService.signOut();
    if (!mounted) {
      return;
    }
    setState(() {
      _googleAccount = null;
      _voiceLinkStatus = null;
      _alexaBusy = false;
    });
  }

  Future<void> _disconnectAlexa() async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    if (idToken == null) {
      return;
    }
    setState(() => _alexaBusy = true);
    await widget.services.householdRepository.disconnectAlexa(idToken);
    await _loadAlexaStatus();
    if (mounted) {
      setState(() => _alexaBusy = false);
    }
  }

  Future<void> _selectAutoDelete(AutoDeleteMinutes value) async {
    setState(() => _autoDeleteMinutes = value);
    await widget.services.settingsService.setAutoDeleteMinutes(value);
  }

  Future<void> _selectItemSize(ListItemSize value) async {
    setState(() => _listItemSize = value);
    await widget.services.settingsService.setListItemSize(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      appBar: AppBar(
        backgroundColor: AppColors.appBackground,
        title: const Text('Settings'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          children: <Widget>[
            _section(
              eyebrow: 'SHARING',
              description: 'Join a list someone else has shared with you using a one-time code.',
              child: _Card(
                children: <Widget>[
                  _SelectableRow(
                    label: 'Join via code',
                    selected: false,
                    showTopBorder: false,
                    onTap: () => showJoinHouseholdSheet(
                      context,
                      redeemInvite: widget.services.inviteService.redeemInvite,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _alexaSection(),
            const SizedBox(height: 28),
            _section(
              eyebrow: 'ABOUT',
              child: _Card(
                children: <Widget>[
                  _Row(
                    label: 'Version',
                    trailing: Text(
                      _version,
                      style: const TextStyle(
                        fontFamily: monoFont,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accentYellow,
                        fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _section(
              eyebrow: 'CHECKED ITEMS',
              description: 'Checked items are automatically deleted after this time.',
              child: _Card(
                children: <Widget>[
                  for (final AutoDeleteMinutes option in AutoDeleteMinutes.values)
                    _SelectableRow(
                      label: 'After ${option.minutes} minutes',
                      selected: option == _autoDeleteMinutes,
                      showTopBorder: option != AutoDeleteMinutes.values.first,
                      onTap: () => _selectAutoDelete(option),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _section(
              eyebrow: 'LIST ITEM SIZE',
              description: 'Controls the row size of shopping list and category items.',
              child: _Card(
                children: <Widget>[
                  for (final ListItemSize option in ListItemSize.values)
                    _SelectableRow(
                      label: option.label,
                      selected: option == _listItemSize,
                      showTopBorder: option != ListItemSize.values.first,
                      onTap: () => _selectItemSize(option),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Google sign-in + Alexa voice-list status (spec 007). Signing in itself
  /// doesn't choose a voice list — that's done per-list from a list's own
  /// actions sheet (FR-002); this section shows whichever list is currently
  /// designated, if any, and lets the user disconnect Alexa (FR-008).
  Widget _alexaSection() {
    final GoogleAccount? account = _googleAccount;
    return _section(
      eyebrow: 'ALEXA',
      description: account == null
          ? 'Sign in with Google to link an Amazon Alexa account to one of your lists.'
          : null,
      child: _Card(
        children: <Widget>[
          if (account == null)
            _SelectableRow(
              label: 'Sign in with Google',
              selected: false,
              showTopBorder: false,
              onTap: _alexaBusy ? () {} : _signIn,
            )
          else ...<Widget>[
            _Row(label: 'Signed in as', trailing: Text(account.email, style: const TextStyle(color: AppColors.textMuted, fontSize: 13))),
            if (_voiceLinkStatus?.designatedListName != null)
              _Row(
                label: 'Voice list',
                trailing: Text(_voiceLinkStatus!.designatedListName!, style: const TextStyle(color: AppColors.textPrimary, fontSize: 14)),
              )
            else
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                child: Text(
                  "Open a list's menu and choose \"Set as Alexa voice list\" to enable voice control.",
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ),
            if (_voiceLinkStatus?.alexaLinked ?? false)
              _SelectableRow(
                label: 'Disconnect Alexa',
                selected: false,
                showTopBorder: true,
                onTap: _alexaBusy ? () {} : _disconnectAlexa,
              ),
            _SelectableRow(
              label: 'Sign out',
              selected: false,
              showTopBorder: true,
              onTap: _alexaBusy ? () {} : _signOut,
            ),
          ],
        ],
      ),
    );
  }

  Widget _section({required String eyebrow, String? description, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          eyebrow,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        if (description != null) ...<Widget>[
          Text(
            description,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 12),
        ],
        child,
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.borderStrong),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.trailing});

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: const TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w500)),
          trailing,
        ],
      ),
    );
  }
}

class _SelectableRow extends StatelessWidget {
  const _SelectableRow({
    required this.label,
    required this.selected,
    required this.showTopBorder,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool showTopBorder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          border: showTopBorder ? const Border(top: BorderSide(color: AppColors.borderStrong)) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            if (selected) const SizedBox(width: 20, height: 20, child: CustomPaint(painter: _CheckmarkPainter())),
          ],
        ),
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.75)
      ..lineTo(size.width * 0.85, size.height * 0.25);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckmarkPainter oldDelegate) => false;
}
