// STITCH-HANDOVER.md §6 (round 5, 2026-09-15): rebuilt against the real
// Stitch-generated "Share List Sheet - Sprout Market" screen
// (`.gstack/browse-reports/stitch-check/html/share-list.html`,
// `id="share-list-modal"`), replacing the earlier dark, disconnected
// bespoke widget this design-system component's docs used to describe as
// "translated" from — that widget (`lib/pages/share_list_sheet.dart`) has
// been retired; this is now the one real, wired implementation.
//
// Real data-model constraints preserved from the retired widget's own doc
// comment (still true, only the presentation changed): a single-use,
// 5-character invite code (`InviteService`/`InviteResult.inviteCode`), no
// shareable deep link/URL ever existed (Clarifications Q3) so the
// Quick-Share row's third option is "Copy Code", not "Copy Link", and the
// code's real `expiresAt` drives the "Active" pill/caption — not a
// hardcoded "48h" (Stitch's own placeholder).
//
// New in this round: an embedded, lighter-weight "Active Collaborators"
// preview (Stitch's own layout addition) fed by real `MembershipInfo`/
// `FmCollaboratorPerson` data — NOT a replacement for the separate, fuller
// `FmCollaboratorsSheet` ("Shared with", owner remove / member leave
// management), which stays untouched as its own entry point. This
// widget's collaborator rows are read-only: no remove/leave affordance.
//
// Product decisions made this round (see STITCH-HANDOVER.md §6 for the
// full trace):
// - This app's data model has no per-person access-tier ("Full access" vs
//   "Can edit") — Stitch's pills are fictional for this app. Replaced with
//   an honest Owner/Member distinction, matching what `MembershipInfo`
//   actually carries (`isOwner`, no tier).
// - `InviteService` has no separate "regenerate" endpoint — "Regenerate"
//   re-runs the exact same `generateInvite` call for a fresh code, rather
//   than being a distinct capability.
// - Stitch's third quick-share icon is a `link` glyph ("Copy Code / Link")
//   — swapped for a copy-icon glyph since this app has never had a
//   shareable URL and a link icon would misleadingly imply one.
// - Graceful degradation (CLAUDE.md): both invite generation and the
//   collaborators preview load already fail gracefully at the service
//   layer (`InviteService`/`MembershipService` — see their own docs); this
//   widget adds its own defensive catch around [loadCollaborators] too, so
//   a caller-side failure shows a muted retry row instead of an unhandled
//   exception or an infinite spinner.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../theme.dart';
import '../overlays/shared_list_dialogs.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';
import 'collaborators_sheet.dart' show FmCollaboratorPerson;

/// A freshly generated (or just-loaded) invite code plus its real expiry —
/// this design-system widget deliberately doesn't import
/// `services/invite_service.dart`'s `InviteResult` (repository/service
/// separation: pages bind services, `lib/design` stays presentation-only),
/// so the caller maps its own `InviteResult` onto this instead.
@immutable
class FmShareInviteResult {
  const FmShareInviteResult({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;
}

/// The "Share Shopping List" bottom sheet (Share List row on the List
/// Options popover, owner only): collects a recipient name, generates a
/// single-use invite code, offers Text/WhatsApp/Copy-code quick actions,
/// and previews who already has access. See this file's header for the
/// full anatomy/decision trace against `share-list.html`.
class FmShareListSheet extends StatefulWidget {
  const FmShareListSheet({
    required this.listName,
    required this.generateInvite,
    required this.loadCollaborators,
    required this.viewerDeviceId,
    this.onRemovePerson,
    this.onShareText,
    this.onShareWhatsApp,
    this.onCopyCode,
    this.isOffline,
    super.key,
  });

  /// Shown as the sheet's subtitle, under "Share Shopping List".
  final String listName;

  /// Generates a fresh invite for [recipientName] (the trimmed, non-empty
  /// name field value). Also used, unchanged, by "Regenerate" — see file
  /// header.
  final Future<FmShareInviteResult> Function(String recipientName) generateInvite;

  /// Loads the list's current collaborators for the embedded preview.
  /// Called once on open, after a removal (to drop anyone else who has
  /// gone), and again right after a successful [generateInvite] (a first
  /// share creates the household this list's membership lives under, so the
  /// caller may only be able to return real data once that's happened — mirrors `ShoppingListPage._load`'s own
  /// re-fetch-after-establish pattern).
  final Future<List<FmCollaboratorPerson>> Function() loadCollaborators;

  /// This device — decides which collaborator row (if any) reads "(You)".
  final String viewerDeviceId;

  /// Removes a member once the owner has confirmed; resolves true if they are gone. Null offers
  /// no Remove action.
  final Future<bool> Function(FmCollaboratorPerson person)? onRemovePerson;

  /// Invoked with the code when "Text / SMS" is tapped.
  final void Function(String code)? onShareText;

  /// Invoked with the code when "WhatsApp" is tapped.
  final void Function(String code)? onShareWhatsApp;

  /// Invoked with the code when "Copy Code" is tapped. This widget then
  /// shows its own 2s "Copied" confirmation regardless of what the
  /// callback does (presentation state).
  final void Function(String code)? onCopyCode;

  /// Drives the "ACTIVE COLLABORATORS" header caption (bug #11, 2026-09-26
  /// QA pass): "Syncing live" was showing even while offline, actively
  /// misleading. `null` (e.g. in tests that don't care) behaves as always
  /// online, matching `ListsHomePage`/`SettingsPage`'s own
  /// `ConnectivityService.isOffline` usage.
  final ValueListenable<bool>? isOffline;

  @override
  State<FmShareListSheet> createState() => _FmShareListSheetState();
}

enum _CollabState { loading, loaded, failed }

class _FmShareListSheetState extends State<FmShareListSheet> {
  final TextEditingController _nameController = TextEditingController();
  FmShareInviteResult? _result;
  bool _loading = false;
  bool _failed = false;
  bool _copied = false;
  Timer? _copiedResetTimer;
  Timer? _expiryTicker;

  _CollabState _collabState = _CollabState.loading;
  List<FmCollaboratorPerson> _collaborators = <FmCollaboratorPerson>[];

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() => setState(() {}));
    unawaited(_loadCollaborators());
  }

  @override
  void dispose() {
    _nameController.dispose();
    _copiedResetTimer?.cancel();
    _expiryTicker?.cancel();
    super.dispose();
  }

  bool get _hasCode => _result != null;

  Future<void> _loadCollaborators() async {
    setState(() => _collabState = _CollabState.loading);
    try {
      final List<FmCollaboratorPerson> people = await widget.loadCollaborators();
      if (!mounted) return;
      setState(() {
        _collaborators = people;
        _collabState = _CollabState.loaded;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _collabState = _CollabState.failed);
    }
  }

  Future<void> _remove(FmCollaboratorPerson person) async {
    if (!await showFmRemovePersonDialog(context, name: person.label)) return;
    if (!mounted || !await widget.onRemovePerson!(person) || !mounted) return;
    setState(() => _collaborators = _collaborators.where((FmCollaboratorPerson p) => p.id != person.id).toList());
    // The household itself may have gone, taking everyone else with it (#152). Only ever drops
    // people, so a stale answer cannot bring the removed person back.
    try {
      final Set<String> remaining =
          (await widget.loadCollaborators()).map((FmCollaboratorPerson p) => p.id).toSet();
      if (!mounted) return;
      setState(() => _collaborators =
          _collaborators.where((FmCollaboratorPerson p) => remaining.contains(p.id)).toList());
    } catch (_) {
      // The removal itself worked; the people already on show stay.
    }
  }

  Future<void> _generate() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty || _loading) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final FmShareInviteResult result = await widget.generateInvite(name);
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
      });
      _expiryTicker?.cancel();
      _expiryTicker = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
      // A first share establishes the household this list's membership now
      // lives under — reload the preview so it reflects that immediately.
      unawaited(_loadCollaborators());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _copy() {
    final FmShareInviteResult? result = _result;
    if (result == null) return;
    widget.onCopyCode?.call(result.code);
    setState(() => _copied = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  String _remainingLabel(DateTime expiresAt) {
    final Duration remaining = expiresAt.difference(DateTime.now());
    if (remaining.isNegative) {
      return 'Expired';
    }
    if (remaining.inHours >= 1) {
      return 'Active ${remaining.inHours}h';
    }
    final int minutes = remaining.inMinutes;
    return 'Active ${minutes < 1 ? 1 : minutes}m';
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Container(
          key: const Key('fm-share-list-sheet'),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            border: Border(top: BorderSide(color: colors.surfaceContainerHigh)),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            boxShadow: FmShadow.sheet,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _dragHandle(colors),
              _header(colors),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _recipientField(colors),
                      const SizedBox(height: 16),
                      if (!_hasCode) _generateButton(colors) else _codeCard(colors),
                      if (_hasCode) ...<Widget>[
                        const SizedBox(height: 16),
                        _quickShareRow(colors),
                      ],
                      const SizedBox(height: 16),
                      _collaboratorsSection(colors),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dragHandle(FmColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Center(
        child: Container(
          width: 40,
          height: 5,
          decoration: BoxDecoration(
            color: colors.outlineVariant.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  Widget _header(FmColorScheme colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.surfaceContainerHigh.withValues(alpha: 0.6))),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.share, size: 20, color: colors.onSecondaryContainer),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Share Shopping List',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    height: 24 / 18,
                    color: colors.onSurface,
                  ),
                ),
                Text(
                  widget.listName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _recipientField(FmColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.person_add_alt_1, size: 16, color: colors.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Share with / Recipient Name',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
            ),
            Text(
              'Step 1 of 2',
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border.all(color: colors.surfaceContainerHigh),
            borderRadius: BorderRadius.circular(12),
          ),
          child: TextField(
            key: const Key('fm-share-list-name-field'),
            controller: _nameController,
            readOnly: _hasCode,
            onSubmitted: (_) => _generate(),
            textInputAction: TextInputAction.done,
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 15,
              color: _hasCode ? colors.onSurfaceVariant : colors.onSurface,
            ),
            decoration: InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
              hintText: 'e.g., Alex & Jamie',
              hintStyle: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 15,
                color: colors.outline,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _generateButton(FmColorScheme colors) {
    final bool enabled = !_loading && _nameController.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 44,
          child: Material(
            color: enabled ? colors.primary : colors.primary.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('fm-share-list-generate'),
              borderRadius: BorderRadius.circular(12),
              onTap: enabled ? _generate : null,
              child: Center(
                child: _loading
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: colors.onPrimary),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.key, size: 18, color: colors.onPrimary),
                          const SizedBox(width: 8),
                          Text(
                            'Generate Invite Code',
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.onPrimary,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
        if (_failed) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Could not generate an invite. Check your connection and try again.',
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 13, color: colors.red),
          ),
        ],
      ],
    );
  }

  Widget _codeCard(FmColorScheme colors) {
    final FmShareInviteResult result = _result!;
    return Container(
      key: const Key('fm-share-list-code-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow.withValues(alpha: 0.7),
        border: Border.all(color: colors.secondaryContainer.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.verified, size: 15, color: colors.primary),
              const SizedBox(width: 4),
              Text(
                'INVITE CODE GENERATED',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: colors.primary,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.timer, size: 12, color: colors.onSecondaryContainer),
                    const SizedBox(width: 4),
                    Text(
                      _remainingLabel(result.expiresAt),
                      key: const Key('fm-share-list-expiry'),
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 11,
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              border: Border.all(color: colors.surfaceContainerHigh),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        'Join Code',
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      Semantics(
                        label: result.code.split('').join(' '),
                        excludeSemantics: true,
                        child: Text(
                          result.code,
                          key: const Key('fm-share-list-code'),
                          style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 4,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Material(
                  color: colors.primaryFixed,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: const Key('fm-share-list-copy'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: _copy,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            _copied ? Icons.check : Icons.content_copy,
                            size: 16,
                            color: colors.onPrimaryFixed,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _copied ? 'Copied' : 'Copy',
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.onPrimaryFixed,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  // Bug #15 (2026-09-26 QA pass): matches the actual
                  // Settings heading (settings_page.dart's Shared Lists
                  // card) verbatim — was "Join via code", a heading that
                  // doesn't exist.
                  'Can also enter code manually in Settings → Redeem invite code',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              GestureDetector(
                key: const Key('fm-share-list-regenerate'),
                onTap: _loading ? null : _generate,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.refresh, size: 14, color: colors.primary),
                    const SizedBox(width: 3),
                    Text(
                      'Regenerate',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _quickShareRow(FmColorScheme colors) {
    final String code = _result!.code;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.share, size: 16, color: colors.primary),
            const SizedBox(width: 6),
            Text(
              'Send via Quick Share',
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: _quickShareButton(
                colors,
                key: const Key('fm-share-list-share-text'),
                label: 'Text / SMS',
                icon: Icons.sms_outlined,
                badgeColor: colors.secondaryFixed.withValues(alpha: 0.5),
                iconColor: colors.secondary,
                onTap: () => widget.onShareText?.call(code),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickShareButton(
                colors,
                key: const Key('fm-share-list-share-whatsapp'),
                label: 'WhatsApp',
                icon: Icons.chat_bubble_outline,
                badgeColor: colors.secondaryContainer,
                iconColor: colors.onSecondaryContainer,
                onTap: () => widget.onShareWhatsApp?.call(code),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _quickShareButton(
                colors,
                key: const Key('fm-share-list-copy-quick'),
                label: 'Copy Code',
                icon: Icons.content_copy,
                badgeColor: colors.surfaceContainer,
                iconColor: colors.primary,
                onTap: _copy,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _quickShareButton(
    FmColorScheme colors, {
    required Key key,
    required String label,
    required IconData icon,
    required Color badgeColor,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: colors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            border: Border.all(color: colors.surfaceContainerHigh),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _collaboratorsSection(FmColorScheme colors) {
    return Container(
      padding: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.surfaceContainerHigh.withValues(alpha: 0.6))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'ACTIVE COLLABORATORS (${_collaborators.length})',
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (_collabState == _CollabState.loaded)
                ValueListenableBuilder<bool>(
                  valueListenable: widget.isOffline ?? const _AlwaysOnline(),
                  builder: (BuildContext context, bool offline, Widget? child) {
                    if (offline) {
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(Icons.cloud_off, size: 14, color: colors.onSurfaceVariant),
                          const SizedBox(width: 4),
                          Text(
                            'No network connection',
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      );
                    }
                    return Text(
                      'Syncing live',
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 11,
                        color: colors.primary,
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_collabState == _CollabState.loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
                ),
              ),
            )
          else if (_collabState == _CollabState.failed)
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    "Couldn't load collaborators — check your connection.",
                    style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 12, color: colors.onSurfaceVariant),
                  ),
                ),
                GestureDetector(
                  key: const Key('fm-share-list-collaborators-retry'),
                  onTap: () => unawaited(_loadCollaborators()),
                  child: Text(
                    'Retry',
                    style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                ),
              ],
            )
          else
            Column(
              children: <Widget>[
                for (final FmCollaboratorPerson person in _collaborators)
                  _CollaboratorRow(
                    key: Key('fm-share-list-collaborator-${person.id}'),
                    person: person,
                    isViewer: person.isViewer(widget.viewerDeviceId),
                    colors: colors,
                    onRemove: widget.onRemovePerson == null || person.isOwner || person.isViewer(widget.viewerDeviceId)
                        ? null
                        : () => unawaited(_remove(person)),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _CollaboratorRow extends StatelessWidget {
  const _CollaboratorRow({
    required this.person,
    required this.isViewer,
    required this.colors,
    this.onRemove,
    super.key,
  });

  final VoidCallback? onRemove;

  final FmCollaboratorPerson person;
  final bool isViewer;
  final FmColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final String initial = person.label.isNotEmpty ? person.label[0].toUpperCase() : '?';
    final String subtitle = person.isOwner
        ? (isViewer ? 'Owner (You)' : 'Owner')
        : (isViewer ? 'Joined via invite (You)' : 'Joined via invite');
    final Color avatarBg = person.isOwner ? colors.primary : colors.secondaryFixed;
    final Color avatarFg = person.isOwner ? colors.onPrimary : colors.onSecondaryFixed;
    final Color pillBg = person.isOwner ? colors.surfaceContainer : colors.secondaryContainer.withValues(alpha: 0.6);
    final Color pillFg = person.isOwner ? colors.onSurfaceVariant : colors.onSecondaryContainer;
    final String pillLabel = person.isOwner ? 'Owner' : 'Member';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: <Widget>[
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(color: avatarBg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              initial,
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: avatarFg,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  person.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (onRemove != null)
            TextButton(
              key: Key('fm-share-list-remove-${person.id}'),
              onPressed: onRemove,
              style: TextButton.styleFrom(foregroundColor: colors.red, visualDensity: VisualDensity.compact),
              child: const Text(
                'Remove',
                style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            )
          else
    Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(999)),
            child: Text(
              pillLabel,
              style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: pillFg),
            ),
          ),
        ],
      ),
    );
  }
}

/// Presents [FmShareListSheet] via a bottom-sheet route matching
/// `share-list.html`'s own shell (`justify-end`, `rounded-t-3xl`,
/// slide-in-from-bottom) — a standard modal bottom sheet, not the shared
/// `FmBottomSheet`/`showFmBottomSheet` shell, since this sheet's header
/// (icon badge + title + subtitle, no "Done" row) doesn't fit
/// that shell's fixed slot, the same reasoning the retired widget's own
/// doc comment already established for this sheet specifically.
Future<void> showFmShareListSheet(
  BuildContext context, {
  required String listName,
  required Future<FmShareInviteResult> Function(String recipientName) generateInvite,
  required Future<List<FmCollaboratorPerson>> Function() loadCollaborators,
  required String viewerDeviceId,
  Future<bool> Function(FmCollaboratorPerson person)? onRemovePerson,
  void Function(String code)? onShareText,
  void Function(String code)? onShareWhatsApp,
  void Function(String code)? onCopyCode,
  ValueListenable<bool>? isOffline,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    // `showModalBottomSheet`'s route attaches to the app-root `Navigator`'s
    // `Overlay`, which sits above `ShoppingListPage`'s local
    // `Theme(data: FmAppTheme.light())` wrapper — so without this explicit
    // `Theme` here, `context.fmColors` inside the sheet falls back to
    // `FmColorScheme.dark()` (same gap as `showFmDestructiveConfirmDialog`/
    // `showFmListOptionsSheet` already work around — see their own headers).
    builder: (_) => Theme(
      data: FmAppTheme.light(),
      child: FmShareListSheet(
        listName: listName,
        generateInvite: generateInvite,
        loadCollaborators: loadCollaborators,
        viewerDeviceId: viewerDeviceId,
        onRemovePerson: onRemovePerson,
        onShareText: onShareText,
        onShareWhatsApp: onShareWhatsApp,
        onCopyCode: onCopyCode,
        isOffline: isOffline,
      ),
    ),
  );
}

/// A `ValueListenable<bool>` that's always `false` and never notifies — the
/// default when no real `ConnectivityService.isOffline` is supplied.
class _AlwaysOnline implements ValueListenable<bool> {
  const _AlwaysOnline();

  @override
  bool get value => false;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
