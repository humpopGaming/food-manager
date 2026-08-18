import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../design/design.dart';
import '../models/google_account.dart';
import '../services/app_services.dart';
import '../services/household_repository.dart';
import '../services/settings_service.dart';
import 'join_household_sheet.dart';
import 'voice_assistant_detail_page.dart';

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
///
/// Rendering is delegated to the design-system `FmSettingsRow`/
/// `FmSettingsGroup` (spec 008, `specs/008-design-system-component-library/
/// extractions/SettingsScreen.md`) — this file only wires the pre-existing
/// `SettingsService`/`GoogleSignInService`/`HouseholdRepository`/
/// `InviteService` calls into those components' `onTap`/`value`/
/// `trailingText` slots. Every service call and navigation trigger below is
/// unchanged from the pre-migration version (FR-010); only the row/card
/// widgets themselves are new. The checked-items-delay and list-item-size
/// PICKERS, and the voice-assistance detail page, remain out of this
/// piece's scope (a separate, not-yet-built inventory item) — see the
/// extraction spec §5/§8 for why the auto-delete/item-size options stay
/// inline here (re-skinned with `FmSettingsRow(selected: ...)`) rather than
/// collapsing into a single row that would point at a picker sheet that
/// doesn't exist yet.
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
    final AutoDeleteMinutes autoDelete =
        await widget.services.settingsService.getAutoDeleteMinutes();
    final ListItemSize itemSize =
        await widget.services.settingsService.getListItemSize();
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
    final GoogleAccount? account =
        widget.services.googleSignInService.currentAccount;
    if (!mounted) {
      return;
    }
    setState(() => _googleAccount = account);
    if (account == null) {
      return;
    }
    VoiceLinkStatus? status;
    try {
      final String? idToken =
          await widget.services.googleSignInService.idToken();
      if (idToken != null) {
        status = await widget.services.householdRepository
            .fetchVoiceLinkStatus(idToken);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_friendlyAuthErrorMessage(e))));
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
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_friendlyAuthErrorMessage(e))));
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
    final FmColorScheme colors = context.fmColors;
    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            FmTopNavBar(
              title: 'Settings',
              showBackButton: true,
              onBack: () => Navigator.of(context).pop(),
            ),
            Expanded(child: _settingsList()),
          ],
        ),
      ),
    );
  }

  Widget _settingsList() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        FmSpacing.settingsScreenPadX,
        FmSpacing.settingsScreenPadTop,
        FmSpacing.settingsScreenPadX,
        FmSpacing.settingsScreenPadBottom,
      ),
      children: <Widget>[
        // Correction to the pre-migration page (SettingsScreen.md §5): the
        // prototype's own label for this row is "Accept shared list" with a
        // trailing chevron (it navigates to `FmJoinSharedListSheet`, which
        // is untouched here — only this trigger row's skin/copy changes),
        // not the pre-migration page's plain, affordance-less "Join via
        // code" row.
        FmSettingsGroup(
          eyebrow: 'Shared lists',
          description:
              'Join a list someone else has shared with you using a one-time code.',
          rows: <Widget>[
            FmSettingsRow(
              label: 'Accept shared list',
              chevron: true,
              onTap: () => showJoinHouseholdSheet(
                context,
                redeemInvite: widget.services.inviteService.redeemInvite,
              ),
            ),
          ],
        ),
        const SizedBox(height: FmSpacing.settingsGroupGap),
        _alexaSection(),
        const SizedBox(height: FmSpacing.settingsGroupGap),
        FmSettingsGroup(
          eyebrow: 'About',
          rows: <Widget>[
            FmSettingsRow(label: 'Version', value: _version),
          ],
        ),
        const SizedBox(height: FmSpacing.settingsGroupGap),
        // Structural gap vs. the prototype from SettingsScreen.md §5, now
        // closed by `specs/008-design-system-component-library/
        // extractions/PickerAndVoiceAssistance.md` §8: the prototype's own
        // single "Delete after" row (value + chevron) opens a separate
        // picker sheet (`FmSettingsOptionPickerSheet`), which now exists.
        FmSettingsGroup(
          eyebrow: 'Checked items',
          rows: <Widget>[
            FmSettingsRow(
              label: 'Delete after',
              trailingText: 'After ${_autoDeleteMinutes.minutes} minutes',
              chevron: true,
              onTap: () => showFmBottomSheet<void>(
                context,
                builder: (_) => FmSettingsOptionPickerSheet<AutoDeleteMinutes>(
                  title: 'Checked items',
                  description:
                      'Checked items are automatically deleted after this time.',
                  selected: _autoDeleteMinutes,
                  onSelect: _selectAutoDelete,
                  options: <FmPickerOption<AutoDeleteMinutes>>[
                    for (final AutoDeleteMinutes option
                        in AutoDeleteMinutes.values)
                      FmPickerOption<AutoDeleteMinutes>(
                        value: option,
                        label: 'After ${option.minutes} minutes',
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: FmSpacing.settingsGroupGap),
        FmSettingsGroup(
          eyebrow: 'List item size',
          rows: <Widget>[
            FmSettingsRow(
              label: 'Row size',
              trailingText: _listItemSize.label,
              chevron: true,
              onTap: () => showFmBottomSheet<void>(
                context,
                builder: (_) => FmSettingsOptionPickerSheet<ListItemSize>(
                  title: 'List item size',
                  description:
                      'Controls the row size of shopping list and category items.',
                  selected: _listItemSize,
                  onSelect: _selectItemSize,
                  options: <FmPickerOption<ListItemSize>>[
                    for (final ListItemSize option in ListItemSize.values)
                      FmPickerOption<ListItemSize>(
                        value: option,
                        label: option.label,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Google sign-in + Alexa voice-list status (spec 007). Signing in itself
  /// doesn't choose a voice list — that's done per-list from a list's own
  /// actions sheet (FR-002); this section shows whichever list is currently
  /// designated, if any, and lets the user disconnect Alexa (FR-008).
  ///
  /// This section's sign-in/signed-in-as/voice-list/disconnect/sign-out
  /// rows have no counterpart in `Food Manager.dc.html`'s Settings block
  /// (the prototype's voice-assistance entry lives on a per-list menu, not
  /// the Settings tab; see `SettingsScreen.md` §8) — kept functionally
  /// identical to the pre-migration page, re-skinned with
  /// `FmSettingsRow`/`FmSettingsGroup`.
  ///
  /// The trailing "Voice assistance" row IS prototype-traced (`Food
  /// Manager.dc.html`'s `openVoiceFromListActions`/`openVoiceFromContext
  /// Menu` → `showVoiceDetail`) — added here as a new, additive entry point
  /// per `specs/008-design-system-component-library/extractions/
  /// PickerAndVoiceAssistance.md` §8: the prototype's own per-list/
  /// hamburger-menu entry point is deliberately left untouched (already
  /// wired to the real designate/unlink-voice-list toggle,
  /// `ListActionsSheet.md` §8), so this Settings-screen row is a second,
  /// additional way to reach the same status/instructions/toggle page,
  /// not a replacement for anything.
  Widget _alexaSection() {
    final GoogleAccount? account = _googleAccount;
    final FmColorScheme colors = context.fmColors;
    final bool alexaLinked = _voiceLinkStatus?.alexaLinked ?? false;
    return FmSettingsGroup(
      eyebrow: 'Alexa',
      description: account == null
          ? 'Sign in with Google to link an Amazon Alexa account to one of your lists.'
          : null,
      rows: <Widget>[
        if (account == null)
          FmSettingsRow(
            label: 'Sign in with Google',
            chevron: true,
            onTap: _alexaBusy ? null : _signIn,
          )
        else ...<Widget>[
          FmSettingsRow(label: 'Signed in as', trailingText: account.email),
          if (_voiceLinkStatus?.designatedListName != null)
            FmSettingsRow(
              label: 'Voice list',
              trailingText: _voiceLinkStatus!.designatedListName!,
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FmSpacing.settingsRowPad,
                vertical: 15,
              ),
              child: Text(
                "Open a list's menu and choose \"Set as Alexa voice list\" to enable voice control.",
                style: FmTypography.settingsGroupDescription
                    .copyWith(color: colors.textMuted, height: 1.4),
              ),
            ),
          if (_voiceLinkStatus?.alexaLinked ?? false)
            FmSettingsRow(
              label: 'Disconnect Alexa',
              onTap: _alexaBusy ? null : _disconnectAlexa,
            ),
          FmSettingsRow(
            label: 'Sign out',
            onTap: _alexaBusy ? null : _signOut,
          ),
        ],
        FmSettingsRow(
          label: 'Voice assistance',
          chevron: true,
          onTap: () => showFmBottomSheet<void>(
            context,
            builder: (_) => FmVoiceAssistanceSheet(
              alexaStatusLabel: alexaLinked ? 'Enabled' : 'Disabled',
              onOpenAlexaDetail: _openVoiceAssistantDetail,
            ),
          ),
        ),
      ],
    );
  }

  void _openVoiceAssistantDetail() {
    final bool alexaLinked = _voiceLinkStatus?.alexaLinked ?? false;
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => VoiceAssistantDetailPage(
          statusEnabled: alexaLinked,
          busy: _alexaBusy,
          onToggle: alexaLinked ? _disconnectAlexa : _signIn,
        ),
      ),
    );
  }
}
