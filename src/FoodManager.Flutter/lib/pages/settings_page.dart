import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/google_account.dart';
import '../models/shopping_list.dart';
import '../services/alexa_connection_service.dart' show AlexaNotSignedInException;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/household_repository.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../services/settings_service.dart';
import '../theme.dart';
import 'alexa_connect_flow.dart';
import 'alexa_troubleshooting_page.dart';
import 'join_household_sheet.dart';

/// Turns a raw exception from the Google sign-in / `FoodManager.Api` calls
/// into a message a user can act on, without exposing exception internals
/// (socket errors, stack traces) in the UI. The original error is always
/// logged via [debugPrint] first — visible in `flutter run`/`adb logcat` —
/// so debugging doesn't require reproducing the failure with a debugger
/// attached.
String _friendlyAuthErrorMessage(Object error) {
  debugPrint('[Settings/Alexa] $error');
  if (error is AlexaNotSignedInException) {
    return 'Sign in with Google first to use Alexa.';
  }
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
  bool _analyticsEnabled = true;
  bool _alexaBusy = false;

  /// The single source of truth (spec 012, research.md §7) — Settings binds to the notifier
  /// exactly like every list drawer, so it can never render a different answer (SC-002).
  VoiceLinkStatus? get _alexa => widget.services.alexaConnectionService.status.value;

  @override
  void initState() {
    super.initState();
    widget.services.alexaConnectionService.status.addListener(_onAlexaChanged);
    _load();
  }

  @override
  void dispose() {
    widget.services.alexaConnectionService.status.removeListener(_onAlexaChanged);
    super.dispose();
  }

  void _onAlexaChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    final ListItemSize itemSize = await widget.services.settingsService.getListItemSize();
    final bool analyticsEnabled = await widget.services.settingsService.getAnalyticsEnabled();
    if (!mounted) {
      return;
    }
    setState(() {
      _version = info.version;
      _autoDeleteMinutes = autoDelete;
      _listItemSize = itemSize;
      _analyticsEnabled = analyticsEnabled;
      _googleAccount = widget.services.googleSignInService.currentAccount;
    });
    await widget.services.alexaConnectionService.refresh();
  }

  Future<void> _signIn() async {
    setState(() => _alexaBusy = true);
    try {
      await widget.services.googleSignInService.signIn();
      await widget.services.alexaConnectionService.refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendlyAuthErrorMessage(e))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _googleAccount = widget.services.googleSignInService.currentAccount;
          _alexaBusy = false;
        });
      }
    }
  }

  /// Runs an Alexa/Account mutation with the busy flag held, and — crucially — always releases it
  /// in `finally` and surfaces failures with a Retry (Workstream D). Without this, any failure
  /// (offline, 401, 409) left `_alexaBusy` stuck true forever, turning every Alexa/Account row
  /// into a silent no-op.
  Future<void> _runAlexaAction(Future<void> Function() action) async {
    setState(() => _alexaBusy = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_friendlyAuthErrorMessage(e)),
          action: SnackBarAction(label: 'Retry', onPressed: () => _runAlexaAction(action)),
        ));
      }
    } finally {
      if (mounted) setState(() => _alexaBusy = false);
    }
  }

  /// A bare sign-out is refused while Alexa is connected (FR-030) — the user is offered
  /// "Disconnect Alexa & sign out" instead. The account is retained server-side (FR-031).
  Future<void> _signOut() async {
    if (_alexa?.alexaLinked ?? false) {
      await _confirmAndSignOutWithAlexa();
      return;
    }
    await _runAlexaAction(() async {
      try {
        await _performSignOut(disconnectAlexa: false);
      } on HouseholdRequestException catch (e) {
        // The account actually still has an active Alexa link (local status stale/missing) — the
        // server refuses a bare sign-out with 409. Offer the combined action rather than a bare
        // Retry that would loop on the identical 409 forever (F6).
        if (e.statusCode != 409) rethrow;
        if (mounted) await _confirmAndSignOutWithAlexa();
      }
    });
  }

  Future<void> _confirmAndSignOutWithAlexa() async {
    final bool? ok = await _confirm(
      'Disconnect Alexa & sign out?',
      "You'll be disconnected from Alexa and signed out on this device. Your lists stay on this device.",
      confirmLabel: 'Disconnect Alexa & sign out',
    );
    if (ok != true) {
      return;
    }
    await _runAlexaAction(() => _performSignOut(disconnectAlexa: true));
  }

  Future<void> _performSignOut({required bool disconnectAlexa}) async {
    final String? idToken = await widget.services.googleSignInService.idToken();
    await widget.services.householdRepository.signOut(disconnectAlexa: disconnectAlexa, googleIdToken: idToken);
    if (disconnectAlexa) {
      await widget.services.analyticsService.disconnected(AnalyticsEntryPoint.settings);
    }
    await widget.services.googleSignInService.signOut();
    // markSignedOut (not refresh): refresh() would hit /users/me with no token, 401, and leave the
    // stale connected status marked stale — every Alexa-aware view would keep showing "connected" (F3).
    widget.services.alexaConnectionService.markSignedOut();
    if (mounted) setState(() => _googleAccount = null);
  }

  Future<void> _connectFromSettings() async {
    widget.services.alexaConnectionService.beginConnect(entryPoint: ConnectEntryPoint.settings);
    await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        builder: (_) => AlexaConnectFlowPage(
          connectionService: widget.services.alexaConnectionService,
          analytics: widget.services.analyticsService,
          entryPoint: ConnectEntryPoint.settings,
        ),
      ),
    );
    await widget.services.alexaConnectionService.refresh();
    // Connected from Settings → there is no originating list, so prompt for one (FR-009).
    if (mounted && (_alexa?.alexaLinked ?? false) && (_alexa?.designatedHouseholdId == null)) {
      await _changeVoiceList();
    }
  }

  Future<void> _changeVoiceList() async {
    final String deviceId = (await widget.services.householdRepository.read()).deviceId;
    final List<ShoppingList> owned = (await widget.services.listRepository.getAllOrdered())
        .where((ShoppingList l) => l.isOwnedByDevice(deviceId))
        .toList();
    if (!mounted || owned.isEmpty) {
      return;
    }
    final ShoppingList? chosen = await showModalBottomSheet<ShoppingList>(
      context: context,
      backgroundColor: AppColors.surfaceCard,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Choose a list for Alexa',
                  style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
            ),
            for (final ShoppingList l in owned)
              ListTile(
                title: Text(l.name, style: const TextStyle(color: AppColors.textPrimary)),
                onTap: () => Navigator.of(context).pop(l),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) {
      return;
    }
    await _runAlexaAction(
      () => widget.services.alexaConnectionService.designateVoiceList(chosen.id, from: AnalyticsEntryPoint.settings),
    );
  }

  Future<void> _disconnectAlexa() async {
    final bool? ok = await _confirm(
      'Disconnect Alexa?',
      "Alexa will stop using your list. You'll stay signed in and your lists are unaffected.",
      confirmLabel: 'Disconnect',
    );
    if (ok != true) {
      return;
    }
    await _runAlexaAction(() async {
      final String? idToken = await widget.services.googleSignInService.idToken();
      await widget.services.householdRepository.disconnectAlexa(idToken ?? '');
      await widget.services.alexaConnectionService.refresh();
      await widget.services.analyticsService.disconnected(AnalyticsEntryPoint.settings);
    });
  }

  Future<void> _setAnalyticsEnabled(bool value) async {
    setState(() => _analyticsEnabled = value);
    try {
      await widget.services.analyticsService.setEnabled(value);
    } catch (e) {
      // setCollectionEnabled throws when Firebase is inert (no google-services.json). Don't leave
      // the toggle showing a state that didn't take (Workstream D).
      debugPrint('[Settings/Privacy] $e');
      if (mounted) {
        setState(() => _analyticsEnabled = !value);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't change the analytics setting. Try again.")),
        );
      }
    }
  }

  Future<bool?> _confirm(String title, String body, {required String confirmLabel}) => showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          backgroundColor: AppColors.surfaceCard,
          title: Text(title, style: const TextStyle(color: AppColors.textPrimary)),
          // textSecondary (6.2:1 on surfaceCard) — textMuted is 3.64:1, fails WCAG 1.4.3 (A1/H).
          content: Text(body, style: const TextStyle(color: AppColors.textSecondary)),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel, style: const TextStyle(color: AppColors.danger)),
            ),
          ],
        ),
      );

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
            _accountSection(),
            const SizedBox(height: 28),
            _privacySection(),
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

  /// Alexa connection status + management (spec 012, FR-027). Mirrors the same
  /// `VoiceLinkStatus` every list drawer renders from. Connecting, changing the
  /// voice list, and disconnecting all live here; disconnecting keeps the user
  /// signed in (FR-029).
  Widget _alexaSection() {
    final VoiceLinkStatus? alexa = _alexa;
    final bool connected = alexa?.alexaLinked ?? false;
    return _section(
      eyebrow: 'ALEXA',
      description: connected ? null : 'Connect Alexa so you can add to a list by voice.',
      child: _Card(
        children: <Widget>[
          if (!connected)
            _SelectableRow(
              label: 'Connect to Alexa',
              selected: false,
              showTopBorder: false,
              onTap: _alexaBusy ? null : _connectFromSettings,
            )
          else ...<Widget>[
            _Row(
              label: 'Connected',
              trailing: Text(alexa?.email ?? '', style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ),
            if (alexa?.designatedListName != null)
              _Row(
                label: 'Voice list',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(alexa!.designatedListName!, style: const TextStyle(color: AppColors.textPrimary, fontSize: 14)),
                    TextButton(onPressed: _alexaBusy ? null : _changeVoiceList, child: const Text('Change')),
                  ],
                ),
              )
            else
              _SelectableRow(
                label: 'Choose a voice list',
                selected: false,
                showTopBorder: true,
                onTap: _alexaBusy ? null : _changeVoiceList,
              ),
            _SelectableRow(
              label: 'Disconnect Alexa',
              selected: false,
              showTopBorder: true,
              onTap: _alexaBusy ? null : _disconnectAlexa,
            ),
          ],
          if (alexa?.isStale ?? false)
            _SelectableRow(
              label: "Couldn't refresh — Retry",
              selected: false,
              showTopBorder: true,
              onTap: _alexaBusy ? null : () => widget.services.alexaConnectionService.refresh(),
            ),
          _SelectableRow(
            label: 'Connecting Alexa — help',
            selected: false,
            showTopBorder: true,
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(builder: (_) => const AlexaTroubleshootingPage()),
            ),
          ),
        ],
      ),
    );
  }

  /// "Signed in" is a capability of the one account, shown separately from the Alexa link
  /// (FR-001). A bare Sign out while connected is blocked (FR-030) — see [_signOut].
  Widget _accountSection() {
    final bool signedIn = (_alexa?.signedIn ?? false) || _googleAccount != null;
    final String? email = _alexa?.email ?? _googleAccount?.email;
    return _section(
      eyebrow: 'ACCOUNT',
      child: _Card(
        children: <Widget>[
          if (signedIn) ...<Widget>[
            _Row(
              label: 'Signed in as',
              trailing: Text(email ?? '', style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
            ),
            _SelectableRow(
              label: 'Sign out',
              selected: false,
              showTopBorder: true,
              onTap: _alexaBusy ? null : _signOut,
            ),
          ] else
            _SelectableRow(
              label: 'Sign in with Google',
              selected: false,
              showTopBorder: false,
              onTap: _alexaBusy ? null : _signIn,
            ),
        ],
      ),
    );
  }

  /// Anonymous usage analytics disclosure + control (spec 012, FR-039). Defaults on.
  Widget _privacySection() {
    return _section(
      eyebrow: 'PRIVACY',
      description: 'Anonymous usage data helps improve the app. It never includes your lists, '
          'items, email or name.',
      child: _Card(
        children: <Widget>[
          Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              value: _analyticsEnabled,
              onChanged: _setAnalyticsEnabled,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              title: const Text('Share anonymous usage data',
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w500)),
            ),
          ),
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

  /// Null while the row's action is unavailable (e.g. an Alexa mutation is in flight). A null tap
  /// handler makes the row non-actionable to screen readers instead of reporting a tappable row
  /// that silently does nothing, and dims the label to match (A11Y).
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color labelColor = onTap == null
        ? AppColors.textFaint
        : (selected ? AppColors.textPrimary : AppColors.textSecondary);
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
                color: labelColor,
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
