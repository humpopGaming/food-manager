import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/design.dart';
import '../services/account_deletion_service.dart';
import '../services/api_config.dart';
import '../services/app_services.dart';
import '../services/feedback_service.dart' show LaunchUri;
import '../design/core/app_mark.dart';

/// "About Food Manager" (spec 020, US2) — everything the Settings page deliberately keeps out of
/// sight until the user taps its bottom "Food Manager" card: the privacy policy, the anonymous
/// usage data toggle (moved here from the old Data & Privacy card), open-source licences and —
/// only when signed in — account deletion. Pops with `true` once the account has been deleted so
/// Settings can refresh its signed-out state.
class AboutPage extends StatefulWidget {
  const AboutPage({
    required this.services,
    required this.version,
    required this.buildNumber,
    this.launch,
    this.accountDeletionService,
    super.key,
  });

  final AppServices services;
  final String version;
  final String buildNumber;

  /// Test seam: how a URL is opened. Defaults to the platform browser.
  final LaunchUri? launch;

  /// Test seam; defaults to `services.accountDeletionService`.
  final AccountDeletionService? accountDeletionService;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  bool _analyticsEnabled = true;
  bool _shareNames = false;
  bool _deleting = false;

  AccountDeletionService get _deletion => widget.accountDeletionService ?? widget.services.accountDeletionService;

  bool get _signedIn =>
      widget.services.googleSignInService.currentAccount != null ||
      (widget.services.alexaConnectionService.status.value?.signedIn ?? false);

  @override
  void initState() {
    super.initState();
    _loadAnalytics();
    _loadShareNames();
  }

  Future<void> _loadShareNames() async {
    final bool share = await widget.services.settingsService.getShareCategorisationNames();
    if (mounted) setState(() => _shareNames = share);
  }

  Future<void> _setShareNames(bool value) async {
    HapticFeedback.selectionClick();
    setState(() => _shareNames = value);
    try {
      await widget.services.categorisationTelemetryService.setShareNames(value);
    } catch (error, stack) {
      widget.services.errorReportingService.report(error, stack, 'about.share_names');
      // Show what is actually saved: turning it off saves first and then clears the queue, so a
      // failure there leaves it off.
      bool stored = !value;
      try {
        stored = await widget.services.settingsService.getShareCategorisationNames();
      } catch (_) {
        // Unreadable: assume the choice did not save.
      }
      if (!mounted) return;
      setState(() => _shareNames = stored);
      if (stored != value) _snack("Couldn't change that setting. Try again.");
    }
  }

  Future<void> _loadAnalytics() async {
    final bool enabled = await widget.services.settingsService.getAnalyticsEnabled();
    if (mounted) setState(() => _analyticsEnabled = enabled);
  }

  Future<void> _setAnalyticsEnabled(bool value) async {
    HapticFeedback.selectionClick();
    setState(() => _analyticsEnabled = value);
    try {
      await widget.services.analyticsService.setEnabled(value);
    } catch (e) {
      // setCollectionEnabled throws when Firebase is inert (no google-services.json). Don't leave
      // the toggle showing a state that didn't take.
      debugPrint('[About/Privacy] $e');
      if (mounted) {
        setState(() => _analyticsEnabled = !value);
        _snack("Couldn't change the analytics setting. Try again.");
      }
    }
  }

  /// The policy is served by the API itself, so a dev build opens the dev API's copy and a release
  /// build the prod one — no prod URL is hard-coded in the client.
  Future<void> _openPrivacyPolicy() async {
    final Uri uri = Uri.parse('$apiBaseUrl/privacy-policy.html');
    bool opened = false;
    try {
      opened = await (widget.launch ?? _defaultLaunch)(uri);
    } catch (_) {
      opened = false;
    }
    if (!opened && mounted) {
      _snack("Couldn't open the privacy policy. Check your connection and try again.");
    }
  }

  static Future<bool> _defaultLaunch(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// `showDialog` attaches to the root Navigator, outside this page's local Theme — wrap the
  /// content explicitly (same pitfall documented on `SettingsPage._confirm`).
  Future<bool?> _confirmDelete() {
    final Brightness brightness = Theme.of(context).brightness;
    final FmColorScheme colors = FmColorScheme.resolve(brightness);
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => Theme(
        data: FmAppTheme.of(brightness),
        child: AlertDialog(
          backgroundColor: colors.surfaceContainerLowest,
          title: Text('Delete your account?', style: TextStyle(color: colors.onSurface)),
          content: SingleChildScrollView(
            child: Text(
              'This permanently deletes your Food Manager account from our servers: your sign-in, '
              'your Alexa connection (voice adds stop working), and any shared lists you own '
              '(they are removed for everyone you shared them with).\n\n'
              'Your lists stay on this phone — you keep your own copy of each, no longer shared. '
              'You can\'t undo this.',
              style: TextStyle(color: colors.onSurfaceVariant, height: 1.4),
            ),
          ),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            TextButton(
              key: const Key('about-delete-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text('Delete account', style: TextStyle(color: colors.red)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteAccount() async {
    if (_deleting) return;
    final bool? confirmed = await _confirmDelete();
    if (confirmed != true || !mounted) return;

    HapticFeedback.heavyImpact();
    setState(() => _deleting = true);
    final AccountDeletionOutcome outcome = await _deletion.deleteAccount();
    if (!mounted) return;
    if (outcome == AccountDeletionOutcome.deleted) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() => _deleting = false);
    _snack("Couldn't delete your account. Check your connection and try again.");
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
                  _header(colors),
                  Expanded(
                    child: ListView(
                      padding: context.fmDense(const EdgeInsets.fromLTRB(16, 16, 16, 28)),
                      children: <Widget>[
                        _identityCard(colors),
                        SizedBox(height: context.fmSpace(14)),
                        _privacyAndLegalCard(colors),
                        if (_signedIn) ...<Widget>[
                          SizedBox(height: context.fmSpace(14)),
                          _deleteAccountCard(colors),
                        ],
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

  Widget _header(FmColorScheme colors) {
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
              'About Food Manager',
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
      padding: context.fmDense(const EdgeInsets.all(16)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.cardOuter),
        boxShadow: FmShadow.card,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
  }

  Widget _identityCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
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
                Text('Version ${widget.version} (Build ${widget.buildNumber})',
                    style: TextStyle(fontSize: 13, color: colors.outline)),
              ],
            ),
          ),
        ],
      ),
    ]);
  }

  Widget _row(FmColorScheme colors, {required Key key, required String label, required VoidCallback onTap}) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        // 14 keeps the row at least 48 tall, the smallest tap target.
        padding: context.fmDense(const EdgeInsets.symmetric(vertical: 14)),
        child: Row(
          children: <Widget>[
            // Wraps at large text sizes.
            Expanded(child: Text(label, style: TextStyle(fontSize: 15, color: colors.onSurface))),
            Icon(Icons.chevron_right, size: 18, color: colors.outline),
          ],
        ),
      ),
    );
  }

  Widget _privacyAndLegalCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
      _row(colors, key: const Key('about-privacy-policy'), label: 'Privacy policy', onTap: _openPrivacyPolicy),
      Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          value: _analyticsEnabled,
          onChanged: _setAnalyticsEnabled,
          activeThumbColor: colors.primary,
          contentPadding: EdgeInsets.zero,
          title: Text('Share anonymous usage data', style: TextStyle(fontSize: 15, color: colors.onSurface)),
          subtitle: Text(
            'Helps us improve grocery categorization and smart suggestions. It never includes '
            'your lists, items, email or name.',
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant, height: 1.4),
          ),
        ),
      ),
      // Spec 033: opt-in, off by default, and says exactly what leaves the phone.
      Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          key: const Key('about-share-names'),
          value: _shareNames,
          onChanged: _setShareNames,
          activeThumbColor: colors.primary,
          contentPadding: EdgeInsets.zero,
          title: Text('Help improve categorisation', style: TextStyle(fontSize: 15, color: colors.onSurface)),
          subtitle: Text(
            'Sends us the exact names of items that were sorted wrongly or not sorted, to improve sorting. '
            'This includes items added earlier or by voice, and names that others on a shared list typed or said. '
            'Names are sent as written, so leave this off if your list has personal details. '
            'Nothing identifies you. Kept for 90 days.',
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant, height: 1.4),
          ),
        ),
      ),
      // UK/EU users must be able to reopen their ad consent choices (UMP); hidden elsewhere and
      // for Premium users, who never see the consent form.
      ValueListenableBuilder<bool>(
        valueListenable: widget.services.adsService.privacyOptionsRequired,
        builder: (BuildContext context, bool required, Widget? _) => required
            ? _row(
                colors,
                key: const Key('about-ad-privacy'),
                label: 'Ad privacy choices',
                onTap: () => widget.services.adsService.showPrivacyOptions(),
              )
            : const SizedBox.shrink(),
      ),
      _row(
        colors,
        key: const Key('about-licenses'),
        label: 'Open Source Licenses',
        onTap: () => showLicensePage(
          context: context,
          applicationName: 'Food Manager',
          applicationVersion: widget.version,
        ),
      ),
    ]);
  }

  Widget _deleteAccountCard(FmColorScheme colors) {
    return _card(colors, children: <Widget>[
      Text('Delete account', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: colors.onSurface)),
      const SizedBox(height: 4),
      Text(
        'Permanently removes your Food Manager account and Alexa connection. Your lists stay on this phone.',
        style: TextStyle(fontSize: 13, color: colors.outline, height: 1.4),
      ),
      SizedBox(height: context.fmSpace(12)),
      OutlinedButton.icon(
        key: const Key('about-delete-account'),
        onPressed: _deleting ? null : _deleteAccount,
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.red,
          side: BorderSide(color: colors.red),
        ),
        icon: _deleting
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.delete_outline),
        label: Text(_deleting ? 'Deleting…' : 'Delete account'),
      ),
    ]);
  }
}
