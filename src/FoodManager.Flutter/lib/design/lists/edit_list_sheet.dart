// STITCH-HANDOVER.md §15/§16 (round 14, 2026-09-16): the "Edit List Sheet -
// Sprout Market" screen (`.gstack/browse-reports/stitch-check/html/
// edit-list-sheet.html`, `data-purpose="edit-list-bottom-sheet"`) —
// supersedes the double-tap `ListActionsSheet` (`lib/pages/
// list_actions_sheet.dart`, still dark/pre-Stitch) the same way the
// Customize Category Sheet superseded the rename-only `FmEditCategorySheet`
// (STITCH-HANDOVER.md §11/§12): this sheet is a strict superset (name +
// icon/color customization + duplicate + share + Alexa + delete, all in one
// place) of what the old sheet did, so the old one is retired rather than
// kept alongside a second, competing double-tap destination.
//
// Real, concrete data-model change (not a display-only restyle) — same
// reasoning the Customize Category Sheet's own header already gives: this
// screen exists to let a user choose and persist a per-list icon/color, so
// `ShoppingList.icon`/`ShoppingList.color` (`models/shopping_list.dart`) and
// `ListRepository.updateAppearance` were added this round. My Lists' own
// card badge (STITCH-HANDOVER.md §13/§14, `lists_home_page.dart`) already
// flagged "no per-list icon variety" as a real gap — this sheet is what
// finally closes it.
//
// Decoupled from `services/` (repository/service separation, same
// convention as `FmEditItemCategoryOption`/`FmShareInviteResult`): the
// caller maps `DrawerAlexaState` (`services/alexa_connection_service.dart`)
// onto this file's own `FmEditListAlexaState`, and `DuplicateListMode`
// selection stays entirely the caller's concern (`onDuplicate` is a plain
// callback, not wired to `showDuplicateListSheet` from in here).
//
// 2026-10-02: the emoji icon picker was replaced by letter badges
// (`FmListBadge`, `list_badge.dart`) with three colour rows: background,
// letters (Auto = contrast-picked white/dark), outline (None by default).
//
// Two decisions flagged rather than silently invented:
// - **The delete zone is collapsed behind a "Delete List" link by
//   default**, expanding to Stitch's inline warning+confirm UI only when
//   tapped — Stitch's own static markup renders it permanently visible,
//   which would mean a destructive section is always on screen even when
//   nobody asked for it. Same content, just not eagerly shown.
// - **Copy changed**: Stitch's "This action cannot be undone" is false for
//   this app — deleting a list already offers a real ~4s undo toast
//   (`ListsHomePageState._deleteList`) — so the inline warning here says so
//   instead of the (inaccurate) irreversibility claim.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import '../tokens/colors.dart';
import '../tokens/list_swatches.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';
import '../premium/more_options_pill.dart';
import 'list_badge.dart';

/// Mirrors `services/alexa_connection_service.dart`'s `DrawerAlexaState`
/// four-state matrix (FR-024) without importing the service layer — see
/// this file's header.
enum FmEditListAlexaState { notConnected, thisList, otherList, noListChosen }

/// Everything the Alexa card shows, as one value, so the caller can keep it current while the sheet
/// is open (a connection check finishing, the voice list being chosen or released, a failure). The
/// sheet is modal: a snackbar raised by the caller would sit behind it, so progress and errors are
/// part of this value and drawn inside the card.
@immutable
class FmEditListAlexaView {
  const FmEditListAlexaView({
    required this.state,
    this.email,
    this.otherListName,
    this.offline = false,
    this.busy = false,
    this.errorMessage,
  });

  final FmEditListAlexaState state;
  final String? email;
  final String? otherListName;
  final bool offline;

  /// A change is in flight: the switch is disabled and shows progress.
  final bool busy;

  /// Why the last change failed; null when there is nothing to report.
  final String? errorMessage;
}

/// The result of committing `FmEditListSheet` via "Save List Changes".
@immutable
class FmEditListResult {
  const FmEditListResult({required this.name, required this.color, this.textColor, this.outlineColor});

  final String name;

  /// Badge background, an `fmListSwatches` id.
  final String color;

  /// Badge letter colour swatch id; null = automatic contrast.
  final String? textColor;

  /// Badge letter outline swatch id; null = no outline.
  final String? outlineColor;
}

/// The Edit List sheet (opened via double-tap on a Lists Home card): a name
/// field, badge colour pickers, Duplicate/Share quick actions, an
/// Alexa sync card, a collapsible delete zone, and a pinned Save action. See
/// this file's header for the full anatomy/decision trace against
/// `edit-list-sheet.html`.
class FmEditListSheet extends StatefulWidget {
  const FmEditListSheet({
    required this.currentName,
    required this.currentColor,
    this.currentTextColor,
    this.currentOutlineColor,
    required this.isOwner,
    required this.onSave,
    required this.onDuplicate,
    required this.onDelete,
    this.onShare,
    this.onLeave,
    this.alexaState = FmEditListAlexaState.notConnected,
    this.alexaEmail,
    this.otherListName,
    this.offline = false,
    this.onConnectToAlexa,
    this.onUseThisListForAlexa,
    this.onStopUsingThisListForAlexa,
    this.premium = false,
    this.onLockedTap,
    this.alexaView,
    super.key,
  });

  /// True when the user has `Feature.moreIcons`: the extra badge colours are
  /// then selectable. Free users see them locked.
  final bool premium;

  /// Called when a free user taps a locked colour. Opens the paywall and
  /// completes with true if they subscribed, which unlocks the sheet in place.
  final Future<bool> Function()? onLockedTap;

  final String currentName;
  final String? currentColor;
  final String? currentTextColor;
  final String? currentOutlineColor;

  /// Gates Share/Delete/Alexa re-point — any member may still rename or
  /// re-customize the badge colours (matches the retired sheet's own rule: no
  /// owner check on rename).
  final bool isOwner;

  /// Invoked with the committed result when "Save List Changes" is tapped
  /// (only when the trimmed name is non-empty). The sheet closes itself
  /// after.
  final ValueChanged<FmEditListResult> onSave;

  /// Invoked when "Duplicate List" is tapped, after the sheet closes itself
  /// — the caller owns the mode-picker follow-up (`showDuplicateListSheet`,
  /// still out of scope for this round, same as `onDelete`'s convention).
  final VoidCallback onDuplicate;

  /// Invoked when "Delete Forever" is confirmed, after the sheet closes.
  final VoidCallback onDelete;

  /// Invoked when "Share & Invite" is tapped, after the sheet closes. Null
  /// hides the button entirely (non-owner).
  final VoidCallback? onShare;

  /// Offered to a member (not the owner) of a shared list; invoked after the sheet closes.
  final VoidCallback? onLeave;

  final FmEditListAlexaState alexaState;
  final String? alexaEmail;
  final String? otherListName;
  final bool offline;
  final VoidCallback? onConnectToAlexa;
  final VoidCallback? onUseThisListForAlexa;
  final VoidCallback? onStopUsingThisListForAlexa;

  /// When given, the Alexa card follows this instead of [alexaState]/[alexaEmail]/[otherListName]/
  /// [offline], which are then only the first frame's values.
  final ValueListenable<FmEditListAlexaView>? alexaView;

  @override
  State<FmEditListSheet> createState() => _FmEditListSheetState();
}

class _FmEditListSheetState extends State<FmEditListSheet> {
  late final TextEditingController _nameController = TextEditingController(text: widget.currentName);
  late final FocusNode _nameFocusNode = FocusNode();
  late String _selectedSwatchId = fmListSwatchById(widget.currentColor)?.id ?? fmDefaultListSwatch.id;
  late String? _selectedTextColor = fmListAccentSwatchById(widget.currentTextColor)?.id;
  late String? _selectedOutlineColor = fmListAccentSwatchById(widget.currentOutlineColor)?.id;
  bool _deleteZoneOpen = false;
  bool _badgeColoursOpen = false;
  late bool _premium = widget.premium;

  Future<void> _lockedTapped() async {
    HapticFeedback.selectionClick();
    final bool unlocked = await (widget.onLockedTap?.call() ?? Future<bool>.value(false));
    if (unlocked && mounted) setState(() => _premium = true);
  }

  @override
  void initState() {
    super.initState();
    _nameController.addListener(() => setState(() {}));
    _nameFocusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  void _save() {
    final String trimmed = _nameController.text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    widget.onSave(FmEditListResult(
      name: trimmed,
      color: _selectedSwatchId,
      textColor: _selectedTextColor,
      outlineColor: _selectedOutlineColor,
    ));
    Navigator.of(context).maybePop();
  }

  void _duplicate() {
    Navigator.of(context).maybePop();
    widget.onDuplicate();
  }

  void _share() {
    Navigator.of(context).maybePop();
    widget.onShare?.call();
  }

  void _delete() {
    // Medium-weight haptic — same tier as every other delete confirmation
    // in the app (MOTION-HAPTICS-SOUND-AUDIT.md §5): destructive commits
    // should feel identical wherever they're triggered from.
    HapticFeedback.mediumImpact();
    Navigator.of(context).maybePop();
    widget.onDelete();
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.92),
        child: Container(
          key: const Key('fm-edit-list-sheet'),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            border: Border(top: BorderSide(color: colors.surfaceContainerHigh)),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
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
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _nameField(colors),
                      const SizedBox(height: 20),
                      _badgeSection(colors),
                      const SizedBox(height: 16),
                      _quickActionsRow(colors),
                      const SizedBox(height: 16),
                      _alexaCard(colors),
                      const SizedBox(height: 16),
                      _deleteZone(colors),
                      const SizedBox(height: 16),
                      _saveButton(colors),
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
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Center(
        child: Container(
          width: 40,
          height: 6,
          decoration: BoxDecoration(
            color: colors.outlineVariant.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  Widget _header(FmColorScheme colors) {
    final String typedName = _nameController.text.trim();
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.surfaceContainer.withValues(alpha: 0.6))),
      ),
      child: Row(
        children: <Widget>[
          KeyedSubtree(
            key: const Key('fm-edit-list-preview'),
            child: FmListBadge(
              name: typedName.isEmpty ? widget.currentName : typedName,
              color: _selectedSwatchId,
              textColor: _selectedTextColor,
              outlineColor: _selectedOutlineColor,
              size: 40,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  'Edit List Details',
                  style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface),
                ),
                Text(
                  widget.currentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(FmColorScheme colors, String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: FmTypography.bodyFontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: colors.onSurfaceVariant,
      ),
    );
  }

  Widget _nameField(FmColorScheme colors) {
    // Letting `InputDecoration` own the field's box (border + fill +
    // contentPadding) rather than wrapping a `Container`-with-fixed-height
    // around an `isCollapsed` `TextField` — the latter left the text
    // pinned to the top instead of vertically centered (bug found
    // 2026-09-17): `isCollapsed` strips the decorator's own centering
    // logic, and a `textAlignVertical` hint on top of a parent-forced
    // tight height did not visibly correct it either. The decorator's
    // normal (non-collapsed) layout centers content within
    // `contentPadding` by construction, so this is centered unconditionally
    // rather than fighting the collapsed layout further.
    final OutlineInputBorder border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide(color: colors.outlineVariant),
    );
    final bool showClear = _nameFocusNode.hasFocus && _nameController.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _sectionLabel(colors, 'LIST NAME'),
        const SizedBox(height: 6),
        TextField(
          key: const Key('fm-edit-list-name-field'),
          controller: _nameController,
          focusNode: _nameFocusNode,
          style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.onSurface),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: colors.surfaceContainerLow,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            border: border,
            enabledBorder: border,
            focusedBorder: border,
            hintText: 'List name',
            hintStyle: TextStyle(color: colors.outline),
            suffixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            suffixIcon: showClear
                ? IconButton(
                    key: const Key('fm-edit-list-name-clear'),
                    icon: Icon(Icons.close, size: 16, color: colors.onSurfaceVariant),
                    padding: EdgeInsets.zero,
                    splashRadius: 16,
                    onPressed: _nameController.clear,
                  )
                : null,
          ),
          onSubmitted: (_) => _save(),
        ),
      ],
    );
  }

  Widget _badgeSection(FmColorScheme colors) {
    // Collapsed by default: three rows of swatches made the sheet look busy. The header's live
    // badge preview still reflects any colour already chosen.
    final Widget toggle = Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: const Key('fm-edit-list-badge-colours-toggle'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _badgeColoursOpen = !_badgeColoursOpen),
        child: Semantics(
          button: true,
          expanded: _badgeColoursOpen,
          child: Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
                border: Border.all(color: colors.outlineVariant), borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: <Widget>[
                Icon(Icons.palette_outlined, size: 16, color: colors.primary),
                const SizedBox(width: 8),
                Text('Badge colours',
                    style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface)),
                const SizedBox(width: 10),
                // A taste of what's inside, so the panel reads as "colours" at a glance.
                for (final FmListSwatch s in fmListSwatches)
                  Container(
                    key: Key('fm-edit-list-badge-colours-dot-${s.id}'),
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: s.color,
                      shape: BoxShape.circle,
                      border: s.color.computeLuminance() > 0.85 ? Border.all(color: colors.outlineVariant) : null,
                    ),
                  ),
                const Spacer(),
                Icon(_badgeColoursOpen ? Icons.expand_less : Icons.expand_more,
                    size: 20, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
    if (!_badgeColoursOpen) return toggle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        toggle,
        const SizedBox(height: 12),
        _swatchRow(
          colors,
          label: 'Background',
          keyPrefix: 'fm-edit-list-swatch',
          swatches: fmListSwatches,
          premiumSwatches: fmPremiumListSwatches,
          showMore: true,
          selectedId: _selectedSwatchId,
          onSelect: (String? id) => setState(() => _selectedSwatchId = id!),
        ),
        const SizedBox(height: 10),
        _swatchRow(
          colors,
          label: 'Letters',
          keyPrefix: 'fm-edit-list-text',
          swatches: fmListAccentSwatches,
          premiumSwatches: fmPremiumListSwatches,
          selectedId: _selectedTextColor,
          noneKey: 'auto',
          noneLabel: 'Auto',
          onSelect: (String? id) => setState(() => _selectedTextColor = id),
        ),
        const SizedBox(height: 10),
        _swatchRow(
          colors,
          label: 'Outline',
          keyPrefix: 'fm-edit-list-outline',
          swatches: fmListAccentSwatches,
          premiumSwatches: fmPremiumListSwatches,
          selectedId: _selectedOutlineColor,
          noneKey: 'none',
          noneLabel: 'None',
          onSelect: (String? id) => setState(() => _selectedOutlineColor = id),
        ),
      ],
    );
  }

  /// One labelled row of [swatches]. When [noneKey] is given, a leading
  /// text chip (Auto/None) selects null.
  Widget _swatchRow(
    FmColorScheme colors, {
    required String label,
    required String keyPrefix,
    required List<FmListSwatch> swatches,
    required List<FmListSwatch> premiumSwatches,
    bool showMore = false,
    required String? selectedId,
    required ValueChanged<String?> onSelect,
    String? noneKey,
    String? noneLabel,
  }) {
    final bool noneSelected = selectedId == null;
    // Label above, circles wrapping below: 8 swatches + Auto/None don't fit
    // beside a label on a phone, and a sideways-scrolling row hid the last ones.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label,
            style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.onSurface)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            if (noneKey != null)
              GestureDetector(
                key: Key('$keyPrefix-$noneKey'),
                onTap: () => onSelect(null),
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: noneSelected ? colors.onSurface : colors.outlineVariant, width: noneSelected ? 2 : 1),
                  ),
                  // widthFactor keeps the chip as wide as its label inside the Wrap.
                  child: Align(
                      widthFactor: 1,
                      child: Text(noneLabel!,
                          style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface))),
                ),
              ),
            for (final FmListSwatch swatch in <FmListSwatch>[
              ...swatches,
              // A Premium colour already in use stays visible and selected after a lapse.
              ...premiumSwatches.where((FmListSwatch s) => _premium || s.id == selectedId),
            ])
              GestureDetector(
                key: Key('$keyPrefix-${swatch.id}'),
                onTap: () => onSelect(swatch.id),
                child: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: swatch.color,
                    shape: BoxShape.circle,
                    border: swatch.id == selectedId
                        ? Border.all(color: colors.onSurface, width: 2)
                        : (swatch.color.computeLuminance() > 0.85 ? Border.all(color: colors.outlineVariant) : null),
                  ),
                  child: swatch.id == selectedId
                      ? Icon(Icons.check, size: 14, color: fmAutoTextColorOn(swatch.color))
                      : null,
                ),
              ),
            if (showMore && !_premium)
              FmMoreOptionsPill(
                key: Key('$keyPrefix-more'),
                emoji: '🎨',
                label: '+${premiumSwatches.length} More',
                onTap: _lockedTapped,
              ),
          ],
        ),
      ],
    );
  }

  Widget _quickActionsRow(FmColorScheme colors) {
    return Row(
      children: <Widget>[
        Expanded(
            child: _quickActionButton(colors,
                key: 'fm-edit-list-duplicate', icon: Icons.content_copy, label: 'Duplicate List', onTap: _duplicate)),
        if (widget.onShare != null) ...<Widget>[
          const SizedBox(width: 10),
          Expanded(
              child: _quickActionButton(colors,
                  key: 'fm-edit-list-share', icon: Icons.share, label: 'Share & Invite', onTap: _share)),
        ],
      ],
    );
  }

  Widget _quickActionButton(FmColorScheme colors,
      {required String key, required IconData icon, required String label, required VoidCallback onTap}) {
    return Material(
      color: colors.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: Key(key),
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration:
              BoxDecoration(border: Border.all(color: colors.outlineVariant), borderRadius: BorderRadius.circular(12)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 15, color: colors.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: FmTypography.bodyFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  FmEditListAlexaView get _staticAlexaView => FmEditListAlexaView(
        state: widget.alexaState,
        email: widget.alexaEmail,
        otherListName: widget.otherListName,
        offline: widget.offline,
      );

  String _alexaSubtitle(FmEditListAlexaView view) {
    final String? email = view.email;
    switch (view.state) {
      case FmEditListAlexaState.notConnected:
        return 'Connect your account to add items by voice.';
      case FmEditListAlexaState.thisList:
        return email == null ? 'Voice-added items sync to this list.' : 'Synced via $email.';
      case FmEditListAlexaState.otherList:
        return 'Alexa is currently using "${view.otherListName ?? 'another list'}".';
      case FmEditListAlexaState.noListChosen:
        return 'Connected — not yet chosen as your Alexa list.';
    }
  }

  void _handleAlexaToggle(FmEditListAlexaView view, bool value) {
    switch (view.state) {
      case FmEditListAlexaState.notConnected:
        widget.onConnectToAlexa?.call();
      case FmEditListAlexaState.thisList:
        if (widget.isOwner && !value) widget.onStopUsingThisListForAlexa?.call();
      case FmEditListAlexaState.otherList:
      case FmEditListAlexaState.noListChosen:
        if (widget.isOwner && value) widget.onUseThisListForAlexa?.call();
    }
  }

  Widget _alexaCard(FmColorScheme colors) {
    final ValueListenable<FmEditListAlexaView>? live = widget.alexaView;
    if (live == null) return _alexaCardFor(colors, _staticAlexaView);
    return ValueListenableBuilder<FmEditListAlexaView>(
      valueListenable: live,
      builder: (BuildContext context, FmEditListAlexaView view, Widget? _) => _alexaCardFor(colors, view),
    );
  }

  Widget _alexaCardFor(FmColorScheme colors, FmEditListAlexaView view) {
    // Toggling is owner-gated (matches the retired sheet's own rule) except
    // the initial "not connected" tap, which any member can start. Never while a change is in flight.
    final bool interactive = !view.busy && (view.state == FmEditListAlexaState.notConnected || widget.isOwner);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: colors.secondaryFixed, borderRadius: BorderRadius.circular(8)),
                child: Icon(Icons.graphic_eq, size: 15, color: colors.onSecondaryFixed),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text('Sync with Amazon Alexa',
                        style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface)),
                    Text(
                      _alexaSubtitle(view),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: colors.onSurfaceVariant),
                    ),
                    if (view.errorMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        // Appears after a tap, so announce it (WCAG 4.1.3).
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            view.errorMessage!,
                            key: const Key('fm-edit-list-alexa-error'),
                            style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 11, fontWeight: FontWeight.w600, color: colors.red),
                          ),
                        ),
                      ),
                    if (view.offline && view.state == FmEditListAlexaState.notConnected)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('No network connection',
                            style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 11, color: colors.red)),
                      ),
                  ],
                ),
              ),
              if (view.busy)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: SizedBox(
                    key: const Key('fm-edit-list-alexa-busy'),
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: colors.primary),
                  ),
                ),
              Switch(
                key: const Key('fm-edit-list-alexa-toggle'),
                value: view.state == FmEditListAlexaState.thisList,
                onChanged: interactive ? (bool value) => _handleAlexaToggle(view, value) : null,
                activeThumbColor: colors.primary,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _deleteZone(FmColorScheme colors) {
    if (!widget.isOwner) {
      if (widget.onLeave == null) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('fm-edit-list-leave'),
          onPressed: () {
            Navigator.of(context).pop();
            widget.onLeave!();
          },
          style: TextButton.styleFrom(foregroundColor: colors.red),
          icon: const Icon(Icons.logout, size: 15),
          label: const Text('Leave List',
              style: TextStyle(fontFamily: FmTypography.bodyFontFamily, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
      );
    }
    if (!_deleteZoneOpen) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('fm-edit-list-delete-open'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _deleteZoneOpen = true),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.delete_outline, size: 15, color: colors.red),
                  const SizedBox(width: 6),
                  Text('Delete List',
                      style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.red)),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      key: const Key('fm-edit-list-delete-zone'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.errorContainer.withValues(alpha: 0.35),
        border: Border.all(color: colors.errorContainer),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(Icons.warning_amber_rounded, size: 16, color: colors.red),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text("Delete '${widget.currentName}'?",
                        style: TextStyle(
                            fontFamily: FmTypography.bodyFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.red)),
                    const SizedBox(height: 2),
                    Text(
                      'All its items will be removed. You can undo this for a few seconds after.',
                      style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 11,
                          color: colors.onSurfaceVariant,
                          height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Material(
                  color: colors.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: const Key('fm-edit-list-delete-cancel'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => _deleteZoneOpen = false),
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          border: Border.all(color: colors.outlineVariant), borderRadius: BorderRadius.circular(10)),
                      child: Text('Cancel',
                          style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: colors.red,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: const Key('fm-edit-list-delete-confirm'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _delete,
                    child: Container(
                      height: 36,
                      alignment: Alignment.center,
                      child: Text('Delete Forever',
                          style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _saveButton(FmColorScheme colors) {
    final bool canSave = _nameController.text.trim().isNotEmpty;
    return Material(
      color: canSave ? colors.primaryContainer : colors.primaryContainer.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: const Key('fm-edit-list-save'),
        borderRadius: BorderRadius.circular(12),
        onTap: canSave ? _save : null,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          child: Text('Save List Changes',
              style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.onPrimary)),
        ),
      ),
    );
  }
}

/// Presents [FmEditListSheet] via `showModalBottomSheet` directly (a bespoke
/// shell, not `showFmBottomSheet` — same reasoning `showFmCustomizeCategorySheet`
/// already gives for its own sheet). Wraps in `FmAppTheme.of(...)` for the
/// same gap-avoidance reason those sheets document.
Future<void> showFmEditListSheet(
  BuildContext context, {
  required String currentName,
  required String? currentColor,
  String? currentTextColor,
  String? currentOutlineColor,
  required bool isOwner,
  required ValueChanged<FmEditListResult> onSave,
  required VoidCallback onDuplicate,
  required VoidCallback onDelete,
  VoidCallback? onShare,
  VoidCallback? onLeave,
  FmEditListAlexaState alexaState = FmEditListAlexaState.notConnected,
  String? alexaEmail,
  String? otherListName,
  bool offline = false,
  VoidCallback? onConnectToAlexa,
  VoidCallback? onUseThisListForAlexa,
  VoidCallback? onStopUsingThisListForAlexa,
  bool premium = false,
  Future<bool> Function()? onLockedTap,
  ValueListenable<FmEditListAlexaView>? alexaView,
}) {
  final Brightness brightness = Theme.of(context).brightness;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => Theme(
      data: FmAppTheme.of(brightness),
      child: FmEditListSheet(
        currentName: currentName,
        currentColor: currentColor,
        currentTextColor: currentTextColor,
        currentOutlineColor: currentOutlineColor,
        isOwner: isOwner,
        onSave: onSave,
        onDuplicate: onDuplicate,
        onDelete: onDelete,
        onShare: onShare,
        onLeave: onLeave,
        alexaState: alexaState,
        alexaEmail: alexaEmail,
        otherListName: otherListName,
        offline: offline,
        onConnectToAlexa: onConnectToAlexa,
        onUseThisListForAlexa: onUseThisListForAlexa,
        onStopUsingThisListForAlexa: onStopUsingThisListForAlexa,
        premium: premium,
        onLockedTap: onLockedTap,
        alexaView: alexaView,
      ),
    ),
  );
}
