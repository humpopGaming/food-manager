import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../design/design.dart';
import '../models/google_account.dart';
import '../models/signed_in_account.dart';
import '../models/shopping_list.dart';
import '../services/alexa_connection_service.dart' show SignOutResult, friendlyAlexaError;
import '../services/analytics_service.dart' show AnalyticsEntryPoint;
import '../services/app_services.dart';
import '../services/entitlement_service.dart';
import '../services/feedback_service.dart';
import '../services/guided_tour_service.dart' show TourSource;
import '../services/household_repository.dart';
import '../services/invite_service.dart';
import '../services/session_token_store.dart' show ConnectEntryPoint;
import '../services/settings_service.dart';
import 'about_page.dart';
import 'alexa_connect_launcher.dart';
import 'alexa_troubleshooting_page.dart';
import 'paywall_page.dart';
import 'linked_sign_in_methods_page.dart';
import 'sign_in_page.dart';
import 'voice_list_picker.dart';
import '../design/core/app_mark.dart';

/// Settings — rebuilt to match Stitch's "Settings - Sprout Market" screen
/// (STITCH-HANDOVER.md §17/§18). Every real feature from the pre-Stitch
/// page survives (Alexa connect/disconnect/voice-list, sign in/out with the
/// FR-030 Alexa-linked guard, join-via-code, auto-delete + item-size prefs,
/// analytics toggle, version); only the visual container and a few
/// deliberately-honest deviations from Stitch's fictional content changed —
/// see the per-section doc comments below for what and why.
class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.services, this.feedbackService, super.key});

  final AppServices services;

  /// Test seam for "Send feedback"; defaults to the real mail-app launcher.
  final FeedbackService? feedbackService;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _version = '';
  String _buildNumber = '';
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;
  ListItemSize _listItemSize = ListItemSize.medium;
  bool _suggestionsEnabled = true;
  int _suggestionCount = SettingsService.defaultSuggestionCount;
  int _cookForCount = SettingsService.defaultCookForCount;
  GoogleAccount? _googleAccount;
  bool _alexaBusy = false;

  final TextEditingController _joinCodeCtrl = TextEditingController();
  bool _joinBusy = false;
  String? _joinError;
  bool _joined = false;

  /// The single source of truth (spec 012, research.md §7) — Settings binds to the notifier
  /// exactly like every list drawer, so it can never render a different answer (SC-002).
  VoiceLinkStatus? get _alexa => widget.services.alexaConnectionService.status.value;

  @override
  void initState() {
    super.initState();
    widget.services.alexaConnectionService.status.addListener(_onAlexaChanged);
    widget.services.authService.account.addListener(_onAlexaChanged);
    _load();
  }

  @override
  void dispose() {
    widget.services.alexaConnectionService.status.removeListener(_onAlexaChanged);
    widget.services.authService.account.removeListener(_onAlexaChanged);
    _joinCodeCtrl.dispose();
    super.dispose();
  }

  void _onAlexaChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    final ListItemSize itemSize = await widget.services.settingsService.getListItemSize();
    final bool suggestionsEnabled = await widget.services.settingsService.getSuggestionsEnabled();
    final int suggestionCount = await widget.services.settingsService.getSuggestionCount();
    final int cookForCount = await widget.services.settingsService.getCookForCount();
    if (!mounted) {
      return;
    }
    setState(() {
      _version = info.version;
      _buildNumber = info.buildNumber;
      _autoDeleteMinutes = autoDelete;
      _listItemSize = itemSize;
      _suggestionsEnabled = suggestionsEnabled;
      _suggestionCount = suggestionCount;
      _cookForCount = cookForCount;
      _googleAccount = widget.services.googleSignInService.currentAccount;
    });
    await widget.services.alexaConnectionService.refresh();
  }

  /// Opens the sign-in page (any method: Amazon, Google, Microsoft or an emailed code). Signing in
  /// never blocks the lists; the page can be left with Back at any time.
  Future<void> _signIn() async {
    final bool? signedIn = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        settings: const RouteSettings(name: '/settings/sign-in'),
        builder: (_) => SignInPage(authService: widget.services.authService),
      ),
    );
    if (signedIn != true) return;
    await widget.services.alexaConnectionService.refresh();
    if (mounted) {
      setState(() => _googleAccount = widget.services.googleSignInService.currentAccount);
    }
  }

  /// Every way to sign in to this account, with add and remove. Anything that changes the account
  /// (a method added, removed or merged) can change what Alexa is linked to, so the Alexa status is
  /// re-read afterwards.
  Future<void> _openLinkedMethods() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/settings/linked-sign-in-methods'),
        builder: (_) => LinkedSignInMethodsPage(
          authService: widget.services.authService,
          onChanged: () => unawaited(widget.services.alexaConnectionService.refresh()),
        ),
      ),
    );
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
          content: Text(friendlyAlexaError(e)),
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
    // Light tick only, not the stronger delete weight — sign-out is
    // reversible and low-stakes compared to deleting a list
    // (MOTION-HAPTICS-SOUND-AUDIT.md §8).
    HapticFeedback.selectionClick();
    final result = await widget.services.alexaConnectionService
        .signOut(disconnectAlexa: disconnectAlexa, from: AnalyticsEntryPoint.settings);
    // The device must end up signed out even if the user left this page meanwhile: the session
    // token and cached account are cleared regardless of `mounted`.
    await widget.services.authService.signOut();
    if (!mounted) return;
    setState(() => _googleAccount = null);
    // The device is signed out either way; say so plainly when the server couldn't be told, since
    // a requested Alexa disconnect then hasn't happened yet.
    if (disconnectAlexa && result == SignOutResult.serverNotNotified) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("Signed out on this device, but Alexa couldn't be disconnected. "
            'Sign in again and disconnect Alexa when you have a connection.'),
      ));
    }
  }

  // Connected from Settings → there is no originating list, so the flow always ends needing one
  // (FR-009). The shared launcher decides that from the service's own status rather than this
  // page's snapshot of it, which is what kept the three entry points consistent (SC-002).
  Future<void> _connectFromSettings() => launchAlexaConnectFlow(
        context,
        services: widget.services,
        entryPoint: ConnectEntryPoint.settings,
        onNeedsVoiceList: () async {
          if (mounted) await _changeVoiceList();
        },
      );

  Future<void> _changeVoiceList() async {
    final List<ShoppingList> owned = await ownedListsForVoice(widget.services);
    if (!mounted || owned.isEmpty) {
      return;
    }
    final ShoppingList? chosen = await showVoiceListPicker(context, owned);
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
      'Alexa stops adding to your lists. The skill stays enabled in the Alexa app: to reconnect, '
          "disable it there and enable it again. You'll stay signed in to Food Manager and your "
          'lists are unaffected.',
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

  late final FeedbackService _feedback = widget.feedbackService ?? FeedbackService();

  Future<void> _sendFeedback() async {
    final bool opened = await _feedback.send();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No email app found. You can write to ${FeedbackService.recipient}')),
      );
    }
  }

  Future<void> _openAbout() async {
    final Object? result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(
        settings: const RouteSettings(name: '/settings/about'),
        builder: (_) => AboutPage(services: widget.services, version: _version, buildNumber: _buildNumber),
      ),
    );
    if (result != true || !mounted) return;
    // The account was deleted from the About page: refresh the signed-out state shown here.
    setState(() => _googleAccount = widget.services.googleSignInService.currentAccount);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Your account has been deleted.')));
  }

  /// `showDialog` inserts into the root `Navigator`'s overlay, OUTSIDE this page's own local
  /// `Theme(data: FmAppTheme.of(...))` wrapper (`build()`) — `context` here is the State's own
  /// (unthemed) context, so a dialog built from it would silently fall back to
  /// `FmColorScheme.dark()` (`FmColorSchemeContext`'s documented fallback) instead of the
  /// palette this page actually uses. Same fix as `destructive_confirm_dialog.dart`'s established
  /// precedent: wrap the dialog's own content in its own `Theme`.
  Future<bool?> _confirm(String title, String body, {required String confirmLabel}) {
    final Brightness brightness = Theme.of(context).brightness;
    final FmColorScheme colors = FmColorScheme.resolve(brightness);
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Theme(
        data: FmAppTheme.of(brightness),
        child: AlertDialog(
          backgroundColor: colors.surfaceContainerLowest,
          title: Text(title, style: TextStyle(color: colors.onSurface)),
          content: Text(body, style: TextStyle(color: colors.onSurfaceVariant)),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(confirmLabel, style: TextStyle(color: colors.red)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectAutoDelete(AutoDeleteMinutes value) async {
    setState(() => _autoDeleteMinutes = value);
    await widget.services.settingsService.setAutoDeleteMinutes(value);
  }

  Future<void> _setSuggestionsEnabled(bool value) async {
    setState(() => _suggestionsEnabled = value);
    await widget.services.settingsService.setSuggestionsEnabled(value);
  }

  Future<void> _setCookForCount(int value) async {
    final int clamped = value.clamp(1, SettingsService.maxCookForCount);
    setState(() => _cookForCount = clamped);
    await widget.services.settingsService.setCookForCount(clamped);
  }

  Future<void> _setSuggestionCount(int value) async {
    final int clamped = value.clamp(0, SettingsService.maxSuggestionCount);
    setState(() => _suggestionCount = clamped);
    await widget.services.settingsService.setSuggestionCount(clamped);
  }

  Future<void> _selectItemSize(ListItemSize value) async {
    setState(() => _listItemSize = value);
    await widget.services.settingsService.setListItemSize(value);
  }

  /// Inline invite-code redemption (Stitch's "Shared Lists" card, §18.2) —
  /// replaces the old `showJoinHouseholdSheet` modal (deleted; it had no
  /// other call site). Real codes are 5 characters (`share_list_sheet.dart`
  /// precedent), not Stitch's fictional 6-digit mock.
  Future<void> _joinWithCode() async {
    final String code = _joinCodeCtrl.text.trim();
    if (code.isEmpty) {
      return;
    }
    setState(() {
      _joinBusy = true;
      _joinError = null;
    });
    try {
      await widget.services.inviteService.redeemInvite(code);
      if (!mounted) return;
      setState(() {
        _joinBusy = false;
        _joined = true;
        _joinCodeCtrl.clear();
      });
    } on RedeemException catch (e) {
      if (!mounted) return;
      setState(() {
        _joinBusy = false;
        _joinError = _messageFor(e.reason);
      });
    } catch (error, stack) {
      widget.services.errorReportingService.report(error, stack, 'settings.join_list');
      if (!mounted) return;
      setState(() {
        _joinBusy = false;
        _joinError = 'Could not join. Check your connection and try again.';
      });
    }
  }

  String _messageFor(RedeemFailureReason reason) => redeemFailureMessage(reason);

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
                  _header(colors),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: <Widget>[
                        _premiumCard(colors),
                        const SizedBox(height: 14),
                        _feedbackCard(colors),
                        const SizedBox(height: 14),
                        _tourCard(colors),
                        const SizedBox(height: 14),
                        if (kDarkModeEnabled) ...<Widget>[
                          _appearanceCard(colors),
                          const SizedBox(height: 14),
                        ],
                        _accountCard(colors),
                        const SizedBox(height: 14),
                        _sharedListsCard(colors),
                        const SizedBox(height: 14),
                        _alexaCard(colors),
                        const SizedBox(height: 14),
                        _behaviorCard(colors),
                        const SizedBox(height: 14),
                        _suggestionsCard(colors),
                        _cookingCard(colors),
                        _aboutCard(colors),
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

  /// Branded header — same eyebrow/badge treatment as `ListsHomePage._header`
  /// (STITCH-HANDOVER.md §2.1's resolved pattern), title "Settings". Stitch's
  /// own header also has a "⋮" context menu button; omitted here — this
  /// screen has no menu of its own actions the way a list's "⋮" does
  /// (YAGNI, not an oversight).
  Widget _header(FmColorScheme colors) {
    return Container(
      // Bug #16 (2026-09-26 QA pass): a fixed `height: 64` clipped/cramped
      // the title against the header at 2.0x system text scale -- a
      // minHeight lets it grow with the "FOOD MANAGER"/"Settings" text
      // stack instead.
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          const FmAppMark(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'FOOD MANAGER',
                  style:
                      TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: colors.primary),
                ),
                Text(
                  'Settings',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: colors.onSurface),
                ),
              ],
            ),
          ),
          _offlineIndicator(colors),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
            child: Icon(Icons.person, size: 18, color: colors.onPrimary),
          ),
        ],
      ),
    );
  }

  /// A quiet "you're offline" glyph beside the title (spec 012 follow-up), same convention as
  /// `ListsHomePage._offlineIndicator`.
  Widget _offlineIndicator(FmColorScheme colors) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.services.connectivityService.isOffline,
      builder: (BuildContext context, bool offline, Widget? child) {
        if (!offline) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Tooltip(
            message: 'No network connection',
            child:
                Icon(Icons.cloud_off, size: 18, color: colors.onSurfaceVariant, semanticLabel: 'No network connection'),
          ),
        );
      },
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

  Widget _cardHeader(
    FmColorScheme colors, {
    required IconData icon,
    required String title,
    required String subtitle,
    Color? badgeColor,
    Color? iconColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: badgeColor ?? colors.tertiaryFixed, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, size: 20, color: iconColor ?? colors.onTertiaryFixed),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
              Text(subtitle, style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }

  /// "Signed in" is a capability of the one account, shown separately from the Alexa link
  /// (FR-001). A bare Sign out while connected is blocked (FR-030) — see [_signOut]. Stitch's
  /// pulsing "Active Sync" badge and stock profile photo are fictional for this app (no
  /// always-on sync signal, no Google profile-photo integration — `GoogleAccount` has no
  /// `photoUrl`) — dropped rather than faked; an initial-letter avatar is used instead, the same
  /// honest-substitution pattern as the Share List Sheet's collaborator rows (STITCH-HANDOVER.md §6).
  Widget _accountCard(FmColorScheme colors) {
    final SignedInAccount? account = widget.services.authService.account.value;
    final bool signedIn = (_alexa?.signedIn ?? false) || _googleAccount != null || account != null;
    // A signed-out status carries an empty email; fall through to the signed-in account, then the
    // Google account, and never index into an empty string (a frame can build between the status
    // flip and our setState).
    final String? statusEmail = (_alexa?.email.isNotEmpty ?? false) ? _alexa!.email : null;
    final String email = statusEmail ?? account?.displayName ?? _googleAccount?.email ?? '';
    final List<SignInMethodInfo> methods = account?.methods ?? const <SignInMethodInfo>[];
    // Accounts can be signed in by Amazon, Microsoft or email too, so never assume Google. With no
    // method list yet, only a restored Google session (pre-feature installs) can be named.
    final String? methodCaption = methods.isNotEmpty
        ? 'Signed in with ${methods.map((SignInMethodInfo m) => SignInProvider.displayName(m.provider)).toSet().join(', ')}'
        : (_googleAccount != null ? 'Signed in with Google' : null);
    return _card(colors, children: <Widget>[
      Text('ACCOUNT',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.0, color: colors.primary)),
      const SizedBox(height: 10),
      if (signedIn) ...<Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: colors.surfaceContainerHigh, shape: BoxShape.circle),
              child: Text(
                (email.isEmpty ? '?' : email.substring(0, 1)).toUpperCase(),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.primary),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Signed in as', style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
                  Text(email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
                  if (methodCaption != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Icon(Icons.link, size: 14, color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(methodCaption, style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
        if (account != null) ...<Widget>[
          const SizedBox(height: 6),
          InkWell(
            key: const Key('settings-linked-methods'),
            borderRadius: BorderRadius.circular(12),
            onTap: _openLinkedMethods,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: <Widget>[
                  Icon(Icons.key_outlined, size: 20, color: colors.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Linked sign-in methods',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.onSurface)),
                  ),
                  Icon(Icons.chevron_right, color: colors.outline),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _alexaBusy ? null : _signOut,
            style: TextButton.styleFrom(
              backgroundColor: colors.errorContainer.withValues(alpha: 0.4),
              foregroundColor: colors.red,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            icon: const Icon(Icons.logout, size: 18),
            label: const Text('Sign out'),
          ),
        ),
      ] else
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            key: const Key('settings-sign-in'),
            onPressed: _alexaBusy ? null : _signIn,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Sign in'),
          ),
        ),
    ]);
  }

  /// "Redeem invite code" inline in the card, matching Stitch's compact
  /// pin-field + Join button (§18.3) — the old separate `showJoinHouseholdSheet`
  /// modal is deleted, this was its only call site.
  Widget _sharedListsCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
      _cardHeader(colors,
          icon: Icons.group_add, title: 'Shared Lists', subtitle: 'Join a family or household shopping pool'),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Redeem invite code', style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Expanded(
                  // Bug #13 (2026-09-26 QA pass): an accessibility-tree
                  // dump found this field with an empty content-
                  // description — the `prefixIcon` apparently keeps
                  // `hintText` from becoming the field's semantic label on
                  // its own, unlike the plain add-item field.
                  child: Semantics(
                    label: 'Enter 5-digit code',
                    child: TextField(
                      controller: _joinCodeCtrl,
                      enabled: !_joinBusy,
                      textAlign: TextAlign.center,
                      textCapitalization: TextCapitalization.characters,
                      maxLength: 5,
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w600, letterSpacing: 3, color: colors.onSurface),
                      decoration: InputDecoration(
                        counterText: '',
                        prefixIcon: Icon(Icons.pin, color: colors.outline, size: 20),
                        hintText: 'Enter 5-digit code',
                        filled: true,
                        fillColor: colors.surfaceContainerLowest,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _joinBusy ? null : _joinWithCode,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: _joinBusy
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary),
                        )
                      : const Text('Join'),
                ),
              ],
            ),
            if (_joined) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.check_circle, size: 14, color: colors.primary),
                  const SizedBox(width: 4),
                  Text("You've joined the shared list.", style: TextStyle(fontSize: 12, color: colors.primary)),
                ],
              ),
            ] else if (_joinError != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(_joinError!, style: TextStyle(fontSize: 12, color: colors.red)),
            ],
          ],
        ),
      ),
    ]);
  }

  /// Alexa connection status + management (spec 012, FR-027). Mirrors the same
  /// `VoiceLinkStatus` every list drawer renders from. Connecting, changing the
  /// voice list, and disconnecting all live here; disconnecting keeps the user
  /// signed in (FR-029). Stitch's masked "Amazon ID" row is fictional for this
  /// app (Alexa is linked by Google identity, not a separate Amazon account) —
  /// replaced with the real linked email, same as the pre-Stitch page.
  Widget _alexaCard(FmColorScheme colors) {
    final VoiceLinkStatus? alexa = _alexa;
    final bool connected = alexa?.alexaLinked ?? false;
    return _card(colors, children: <Widget>[
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.mic, size: 20, color: colors.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text('Amazon Alexa',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
                    if (connected) ...<Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: colors.primaryFixed, borderRadius: BorderRadius.circular(999)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: colors.primary, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 4),
                            Text('Connected',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w600, color: colors.onPrimaryFixedVariant)),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  connected
                      ? 'Voice restock enabled for smart kitchen displays'
                      : 'Connect Alexa so you can add to a list by voice.',
                  style: TextStyle(fontSize: 13, color: colors.outline),
                ),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (!connected)
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _alexaBusy ? null : _connectFromSettings,
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Connect to Alexa'),
          ),
        )
      else ...<Widget>[
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: <Widget>[
              Icon(Icons.sync, size: 18, color: colors.tertiary),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
                    children: <InlineSpan>[
                      const TextSpan(text: 'Signed in as '),
                      TextSpan(
                          text: alexa?.email ?? '',
                          style: TextStyle(fontWeight: FontWeight.w700, color: colors.onSurface)),
                    ],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: _alexaBusy ? null : () => widget.services.alexaConnectionService.refresh(),
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('Sync'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: <Widget>[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Default Voice List', style: TextStyle(fontSize: 12, color: colors.onSurface)),
                  Text(
                      alexa?.designatedListName == null
                          ? 'Not yet chosen — pick a list for Alexa to add items to'
                          : 'Spoken items land here',
                      style: TextStyle(fontSize: 13, color: colors.outline)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (alexa?.designatedListName != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration:
                            BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          alexa!.designatedListName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.onSurface),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _alexaBusy ? null : _changeVoiceList,
                    style: TextButton.styleFrom(
                      backgroundColor: colors.secondaryContainer,
                      foregroundColor: colors.onSecondaryContainer,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    child: Text(alexa?.designatedListName == null ? 'Choose' : 'Change'),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (alexa?.isStale ?? false) ...<Widget>[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _alexaBusy ? null : () => widget.services.alexaConnectionService.refresh(),
            child: const Text("Couldn't refresh — Retry"),
          ),
        ],
        const SizedBox(height: 4),
        // A Wrap, not a Row: both buttons side by side overflowed by 12px on a real Pixel. On a
        // narrow screen or large text the second button now drops to its own line instead.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              TextButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    settings: const RouteSettings(name: '/alexa/troubleshooting'),
                    builder: (_) => const AlexaTroubleshootingPage(),
                  ),
                ),
                icon: const Icon(Icons.open_in_new, size: 14),
                label: const Text('Connecting Alexa — help'),
              ),
              TextButton(
                onPressed: _alexaBusy ? null : _disconnectAlexa,
                style: TextButton.styleFrom(foregroundColor: colors.red),
                child: const Text('Disconnect Alexa'),
              ),
            ],
          ),
        ),
      ],
    ]);
  }

  /// "Pantry & List Behavior" (§18.4). Stitch's fictional 5-option auto-delete set (including a
  /// "Never" option) and its illustrative density-preview art are restyled around this app's real
  /// data: [AutoDeleteMinutes] has exactly 4 values (a clean 4-up segmented row, no odd span-2
  /// "Never" cell needed) and [ListItemSize] maps 1:1 onto Stitch's Compact/Comfortable/Spacious
  /// three-way density picker.
  Widget _behaviorCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
      _cardHeader(colors,
          icon: Icons.tune, title: 'Pantry & List Behavior', subtitle: 'Customize cleanup and shopping view'),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: <Widget>[
            Text('Auto-delete checked items', style: TextStyle(fontSize: 12, color: colors.onSurface)),
            Text(_autoDeleteMinutes.label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colors.primary)),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: <Widget>[
            for (final AutoDeleteMinutes option in AutoDeleteMinutes.values)
              Expanded(
                child: _pill(
                  colors,
                  label: '${option.minutes}m',
                  selected: option == _autoDeleteMinutes,
                  onTap: () => _selectAutoDelete(option),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: <Widget>[
            Text('Item row density', style: TextStyle(fontSize: 12, color: colors.onSurface)),
            Text(_listItemSize == ListItemSize.medium ? 'Comfortable (Default)' : _densityLabel(_listItemSize),
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colors.secondary)),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Row(
        children: <Widget>[
          for (final ListItemSize option in ListItemSize.values) ...<Widget>[
            if (option != ListItemSize.values.first) const SizedBox(width: 8),
            Expanded(child: _densityOption(colors, option)),
          ],
        ],
      ),
    ]);
  }

  /// Smart item suggestions (#77, Premium): an on/off switch and how many chips the add bar shows.
  /// Free users have nothing to configure, so the card is not shown to them. Everything here is
  /// on-device; the history it draws on never leaves the phone.
  Widget _suggestionsCard(FmColorScheme colors) {
    final EntitlementService entitlement = widget.services.entitlementService;
    return ValueListenableBuilder<bool>(
      valueListenable: entitlement.isPremiumListenable,
      builder: (BuildContext context, bool premium, Widget? child) {
        if (!entitlement.has(Feature.listPrediction)) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _card(colors, children: <Widget>[
            _cardHeader(colors,
                icon: Icons.auto_awesome,
                title: 'Smart suggestions',
                subtitle: 'Items you usually buy, while you type'),
            const SizedBox(height: 4),
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                key: const Key('settings-suggestions-switch'),
                value: _suggestionsEnabled,
                onChanged: (bool value) {
                  HapticFeedback.selectionClick();
                  unawaited(_setSuggestionsEnabled(value));
                },
                activeThumbColor: colors.primary,
                contentPadding: EdgeInsets.zero,
                title: Text('Suggest items as I type', style: TextStyle(fontSize: 15, color: colors.onSurface)),
                subtitle: Text(
                  'Based on what you have added before. Kept on this phone only.',
                  style: TextStyle(fontSize: 13, color: colors.outline, height: 1.4),
                ),
              ),
            ),
            if (_suggestionsEnabled)
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Suggestions to show', style: TextStyle(fontSize: 15, color: colors.onSurface)),
                  ),
                  IconButton(
                    key: const Key('settings-suggestions-count-dec'),
                    tooltip: 'Show fewer suggestions',
                    onPressed: _suggestionCount > 0 ? () => unawaited(_setSuggestionCount(_suggestionCount - 1)) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    key: const Key('settings-suggestions-count'),
                    width: 28,
                    child: Text(
                      '$_suggestionCount',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.onSurface),
                    ),
                  ),
                  IconButton(
                    key: const Key('settings-suggestions-count-inc'),
                    tooltip: 'Show more suggestions',
                    onPressed: _suggestionCount < SettingsService.maxSuggestionCount
                        ? () => unawaited(_setSuggestionCount(_suggestionCount + 1))
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
          ]),
        );
      },
    );
  }

  /// "I usually cook for N" (#76, Premium): how many servings a recipe opens scaled to. Shared by
  /// Recipes and, later, the Meal Planner. Free users have no recipes, so the card is not shown.
  Widget _cookingCard(FmColorScheme colors) {
    final EntitlementService entitlement = widget.services.entitlementService;
    return ValueListenableBuilder<bool>(
      valueListenable: entitlement.isPremiumListenable,
      builder: (BuildContext context, bool premium, Widget? child) {
        if (!entitlement.has(Feature.recipes)) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: _card(colors, children: <Widget>[
            _cardHeader(colors,
                icon: Icons.restaurant, title: 'Cooking', subtitle: 'Used to scale recipes to your household'),
            const SizedBox(height: 4),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text('I usually cook for', style: TextStyle(fontSize: 15, color: colors.onSurface)),
                ),
                IconButton(
                  key: const Key('settings-cookfor-dec'),
                  tooltip: 'Cook for fewer people',
                  onPressed: _cookForCount > 1 ? () => unawaited(_setCookForCount(_cookForCount - 1)) : null,
                  icon: const Icon(Icons.remove),
                ),
                SizedBox(
                  key: const Key('settings-cookfor-count'),
                  width: 28,
                  child: Text(
                    '$_cookForCount',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.onSurface),
                  ),
                ),
                IconButton(
                  key: const Key('settings-cookfor-inc'),
                  tooltip: 'Cook for more people',
                  onPressed: _cookForCount < SettingsService.maxCookForCount
                      ? () => unawaited(_setCookForCount(_cookForCount + 1))
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ]),
        );
      },
    );
  }

  String _densityLabel(ListItemSize size) => switch (size) {
        ListItemSize.small => 'Compact',
        ListItemSize.medium => 'Comfortable (Default)',
        ListItemSize.large => 'Spacious',
      };

  Widget _pill(FmColorScheme colors, {required String label, required bool selected, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.surfaceContainerLowest : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected ? FmShadow.card : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? colors.primary : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _densityOption(FmColorScheme colors, ListItemSize option) {
    final bool selected = option == _listItemSize;
    final ItemSizeSpec spec = option.spec;
    return InkWell(
      onTap: () => _selectItemSize(option),
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: selected ? colors.secondaryContainer.withValues(alpha: 0.4) : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          boxShadow: selected ? FmShadow.card : null,
        ),
        child: Column(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: colors.surfaceContainerLowest, borderRadius: BorderRadius.circular(4)),
              child: Column(
                children: <Widget>[
                  Container(
                    height: spec.checkboxSize / 4,
                    margin: const EdgeInsets.only(bottom: 3),
                    decoration: BoxDecoration(
                      color: selected ? colors.secondaryFixedDim : colors.surfaceVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  FractionallySizedBox(
                    widthFactor: 0.65,
                    child: Container(
                      height: spec.checkboxSize / 5,
                      decoration: BoxDecoration(
                        color: selected ? colors.secondaryFixedDim.withValues(alpha: 0.6) : colors.surfaceVariant,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            // Bug #16 (2026-09-26 QA pass): at 1.5x-2.0x system text scale,
            // "Comfortable" wrapped mid-word ("Comfortabl / e") in this
            // narrow chip -- forcing a single line with ellipsis avoids the
            // hyphen-less break without changing the label's copy.
            Text(
              _densityLabel(option).replaceAll(' (Default)', ''),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? colors.secondary : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Anonymous usage analytics disclosure + control (spec 012, FR-039). Defaults on. Uses
  /// [SwitchListTile] (not a bare [Switch]) so tapping the label — not just the thumb — toggles
  /// it (A3); `SwitchListTile` already handles switch-vs-row tap disambiguation correctly, which
  /// a hand-rolled `InkWell`-wrapped `Switch` would risk double-toggling.
  /// Dark mode (spec 014 dark-mode follow-up, 2026-09-18) — no Stitch screen
  /// covers this row (Botanical Nocturne is a color system, not its own
  /// mockup), so it follows this page's own established card pattern
  /// instead. Placed first/near the top per the user's own placement
  /// request. The switch reflects the app's *current effective* brightness
  /// (device setting until overridden, the explicit override after) rather
  /// than a separate "is dark mode on" flag, via a `ValueListenableBuilder`
  /// on `themeModeNotifier` so it stays in sync if changed elsewhere.
  Widget _appearanceCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
      _cardHeader(colors, icon: Icons.dark_mode, title: 'Appearance', subtitle: 'Choose how Food Manager looks'),
      const SizedBox(height: 4),
      ValueListenableBuilder<ThemeMode>(
        valueListenable: widget.services.settingsService.themeModeNotifier,
        builder: (BuildContext context, ThemeMode mode, _) {
          final bool isDark = mode == ThemeMode.dark ||
              (mode == ThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
          return Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              value: isDark,
              onChanged: (bool value) {
                HapticFeedback.selectionClick();
                unawaited(
                  widget.services.settingsService.setThemeMode(value ? ThemeMode.dark : ThemeMode.light),
                );
              },
              activeThumbColor: colors.primary,
              contentPadding: EdgeInsets.zero,
              title: Text('Dark mode', style: TextStyle(fontSize: 15, color: colors.onSurface)),
              subtitle: Text(
                'Botanical Nocturne — easier on the eyes for dim kitchens and late-night lists.',
                style: TextStyle(fontSize: 13, color: colors.outline, height: 1.4),
              ),
            ),
          );
        },
      ),
    ]);
  }

  /// Paywall entry (#74): "Go Premium" for a free user, a plain confirmation once subscribed.
  Widget _premiumCard(FmColorScheme colors) {
    final EntitlementService entitlement = widget.services.entitlementService;
    return ValueListenableBuilder<bool>(
      valueListenable: entitlement.isPremiumListenable,
      builder: (BuildContext context, bool premium, Widget? child) {
        return InkWell(
          key: const Key('settings-premium-card'),
          onTap: premium
              ? null
              : () => Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(builder: (_) => PaywallPage(entitlement: entitlement)),
                  ),
          borderRadius: BorderRadius.circular(FmRadius.cardOuter),
          child: _card(colors, children: <Widget>[
            _cardHeader(
              colors,
              icon: premium ? Icons.verified : Icons.workspace_premium,
              title: premium ? 'Premium active' : 'Go Premium',
              subtitle: premium
                  ? 'No ads, recipes and meal planning are unlocked'
                  : 'Remove ads and unlock recipes and meal planning',
            ),
          ]),
        );
      },
    );
  }

  /// "Send feedback" (spec 020, US1) — first thing on the page. Opens the mail app; see
  /// [FeedbackService] for what the message carries (version/device only, never user content).
  Widget _feedbackCard(FmColorScheme colors) {
    return InkWell(
      key: const Key('settings-send-feedback'),
      onTap: _sendFeedback,
      borderRadius: BorderRadius.circular(FmRadius.cardOuter),
      child: _card(colors, children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: colors.tertiaryFixed, borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.mail_outline, size: 20, color: colors.onTertiaryFixed),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Send feedback',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
                  Text('Tell us what is working and what is not',
                      style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: colors.outline),
          ],
        ),
      ]),
    );
  }

  /// "How Food Manager works": starts the guided tour (the shell moves to My Lists for it), and
  /// the switch for tips about features the user hasn't tried yet.
  Widget _tourCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
      InkWell(
        key: const Key('settings-onboarding-tour'),
        onTap: () => unawaited(widget.services.guidedTour.start(TourSource.settings)),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration:
                  BoxDecoration(color: colors.primary.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.lightbulb_outline, size: 20, color: colors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('How Food Manager works',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
                  Text('Take the tour again', style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: colors.outline),
          ],
        ),
      ),
      const SizedBox(height: 4),
      ListenableBuilder(
        listenable: widget.services.featureTips,
        // Its own Material, so the switch's ink shows on the card's coloured box.
        builder: (BuildContext context, Widget? _) => Material(
          type: MaterialType.transparency,
          child: SwitchListTile(
            key: const Key('settings-tips-switch'),
            value: widget.services.featureTips.enabled,
            onChanged: (bool value) {
              HapticFeedback.selectionClick();
              unawaited(widget.services.featureTips.setEnabled(value));
            },
            activeThumbColor: colors.primary,
            contentPadding: EdgeInsets.zero,
            title: Text('Show tips', style: TextStyle(fontSize: 15, color: colors.onSurface)),
            subtitle: Text(
              'A short tip at the top of a page about a feature you haven\'t tried yet.',
              style: TextStyle(fontSize: 13, color: colors.outline, height: 1.4),
            ),
          ),
        ),
      ),
    ]);
  }

  /// The bottom "Food Manager" card (spec 020, US2): shows the name and version and is the only way
  /// to reach the About page — privacy policy, analytics toggle, open-source licences and account
  /// deletion are deliberately not shown on this page.
  Widget _aboutCard(FmColorScheme colors) {
    return InkWell(
      key: const Key('settings-about-card'),
      onTap: _openAbout,
      borderRadius: BorderRadius.circular(FmRadius.cardOuter),
      child: _card(colors, children: <Widget>[
        Row(
          children: <Widget>[
            const FmAppMark(size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Food Manager',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: colors.onSurface)),
                  Text('Version $_version (Build $_buildNumber)',
                      style: TextStyle(fontSize: 13, color: colors.outline)),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: colors.outline),
          ],
        ),
      ]),
    );
  }
}
