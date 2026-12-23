// App redesign (Stitch, spec 014): the Shopping List screen's "LIST
// OPTIONS" sheet, read from the "Shopping List - Context Menu Open" Stitch
// screen (2026-09-14). Replaces `ShoppingListPage`'s plain-text
// `PopupMenuButton` overflow menu with icon + title + one-line-description
// rows and a separated destructive row — Stitch's own visual language for
// this menu, not present anywhere else in the app yet.
//
// STITCH-HANDOVER.md §3.1 (2026-09-15): the real `context-menu.html` markup
// showed this is a small (`w-72`, 288px) top-right anchored dropdown
// popover with a light scrim behind it — not a full-width bottom sheet.
// Round 3 had built this on `showFmBottomSheet`; rebuilt here as a custom
// `Overlay`/`OverlayEntry` popover anchored to the "⋮" button's own
// `RenderBox` (via the `anchorKey` the caller supplies), matching Stitch's
// `absolute right-3 top-1` positioning relative to the app bar.
//
// Not to be confused with `pages/list_actions_sheet.dart`'s
// `ListActionsSheet` — that's a different sheet, for a different screen
// (Lists Home's double-tap actions), out of scope for this unit.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// Which token pair a [FmListOptionRow]'s icon badge draws from —
/// STITCH-HANDOVER.md §3.2's per-row tint table. Destructive rows ignore
/// this (they always use the error tint) — see [FmListOptionRow.destructive].
enum FmListOptionTint { primary, secondary, tertiary }

/// One row in [FmListOptionsSheet]: an icon, a title, a one-line
/// description, and an optional trailing badge (e.g. "VOICE").
class FmListOptionRow {
  const FmListOptionRow({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.badge,
    this.destructive = false,
    this.tint = FmListOptionTint.primary,
    this.trailingIcon,
    this.key,
  });

  /// Marks the row, e.g. for the guided tour's spotlight.
  final Key? key;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;
  final String? badge;

  /// Red icon/title, no chevron, visually separated below a divider — for
  /// the one terminal, destructive action (Delete List).
  final bool destructive;

  /// Icon badge tint (ignored when [destructive] is true) — see
  /// STITCH-HANDOVER.md §3.2's table.
  final FmListOptionTint tint;

  /// Trailing glyph, defaulting to `Icons.chevron_right`. Ignored (no
  /// trailing glyph at all) when [destructive] is true.
  final IconData? trailingIcon;
}

/// Shows the popover anchored below-right of [anchorKey]'s widget (the "⋮"
/// button that opened it — see STITCH-HANDOVER.md §3.1); pops as soon as a
/// row is tapped, then invokes that row's [FmListOptionRow.onTap].
Future<void> showFmListOptionsSheet(
  BuildContext context, {
  required GlobalKey anchorKey,
  required int itemCount,
  required List<FmListOptionRow> rows,
  FmListOptionRow? destructiveRow,
  // For the guided tour: marks the card for its spotlight, and closes the menu when it completes.
  Key? cardKey,
  Future<void>? dismissWhen,
}) async {
  final RenderBox? anchorBox = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  if (anchorBox == null) {
    return;
  }
  final OverlayState overlay = Overlay.of(context, rootOverlay: true);
  final RenderBox overlayBox = overlay.context.findRenderObject()! as RenderBox;

  final Offset anchorBottomRight = anchorBox.localToGlobal(
    anchorBox.size.bottomRight(Offset.zero),
    ancestor: overlayBox,
  );
  final double right = (overlayBox.size.width - anchorBottomRight.dx).clamp(12.0, double.infinity);
  final double top = anchorBottomRight.dy + 4;

  final Completer<VoidCallback?> completer = Completer<VoidCallback?>();
  late final OverlayEntry entry;
  void close(VoidCallback? action) {
    if (!completer.isCompleted) {
      completer.complete(action);
    }
  }

  entry = OverlayEntry(
    builder: (_) => _FmListOptionsPopover(
      top: top,
      right: right,
      itemCount: itemCount,
      rows: rows,
      destructiveRow: destructiveRow,
      cardKey: cardKey,
      onSelect: close,
      onDismiss: () => close(null),
    ),
  );
  unawaited(dismissWhen?.then((_) => close(null)));
  overlay.insert(entry);
  final VoidCallback? action = await completer.future;
  entry.remove();
  action?.call();
}

/// The `Overlay`-hosted popover: a light dismiss-on-tap scrim behind a
/// small `w-72`-equivalent rounded card, fading + scaling in from its
/// top-right anchor — see STITCH-HANDOVER.md §3.1.
class _FmListOptionsPopover extends StatefulWidget {
  const _FmListOptionsPopover({
    required this.top,
    required this.right,
    required this.itemCount,
    required this.rows,
    required this.destructiveRow,
    required this.onSelect,
    required this.onDismiss,
    this.cardKey,
  });

  final Key? cardKey;
  final double top;
  final double right;
  final int itemCount;
  final List<FmListOptionRow> rows;
  final FmListOptionRow? destructiveRow;
  final ValueChanged<VoidCallback?> onSelect;
  final VoidCallback onDismiss;

  @override
  State<_FmListOptionsPopover> createState() => _FmListOptionsPopoverState();
}

class _FmListOptionsPopoverState extends State<_FmListOptionsPopover> with SingleTickerProviderStateMixin {
  // Stitch's own entrance: `animate-in fade-in zoom-in-95 duration-150`.
  static const Duration _duration = Duration(milliseconds: 150);

  late final AnimationController _controller = AnimationController(vsync: this, duration: _duration)..forward();
  bool _closing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _close(VoidCallback? action) async {
    if (_closing) {
      return;
    }
    _closing = true;
    await _controller.reverse();
    if (action != null) {
      widget.onSelect(action);
    } else {
      widget.onDismiss();
    }
  }

  @override
  Widget build(BuildContext context) {
    final CurvedAnimation curved = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_close(null)),
              // `bg-on-surface/10` — a light scrim, not a heavy modal
              // barrier; the rest of the screen stays visible behind it.
              child: FadeTransition(
                opacity: curved,
                child: ColoredBox(
                  color: context.fmColors.onSurface.withValues(alpha: 0.1),
                ),
              ),
            ),
          ),
          Positioned(
            top: widget.top,
            right: widget.right,
            width: 288,
            child: FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.95, end: 1).animate(curved),
                alignment: Alignment.topRight,
                child: _FmListOptionsCard(
                  key: widget.cardKey,
                  itemCount: widget.itemCount,
                  rows: widget.rows,
                  destructiveRow: widget.destructiveRow,
                  onSelect: (VoidCallback action) => unawaited(_close(action)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FmListOptionsCard extends StatelessWidget {
  const _FmListOptionsCard({
    required this.itemCount,
    required this.rows,
    required this.destructiveRow,
    required this.onSelect,
    super.key,
  });

  final int itemCount;
  final List<FmListOptionRow> rows;
  final FmListOptionRow? destructiveRow;
  final ValueChanged<VoidCallback> onSelect;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(FmRadius.sheet),
          border: Border.all(color: colors.outlineVariant),
          boxShadow: FmShadow.sheet,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.surfaceContainerLow)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'LIST OPTIONS',
                    style: FmTypography.settingsEyebrow.copyWith(color: colors.onSurfaceVariant),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: colors.secondaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$itemCount ${itemCount == 1 ? 'item' : 'items'}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final FmListOptionRow row in rows) _row(context, row),
                  if (destructiveRow != null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      child: Divider(height: 1, color: colors.borderSubtle),
                    ),
                    _row(context, destructiveRow!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, FmListOptionRow row) {
    final FmColorScheme colors = context.fmColors;
    final Color iconAndTitleColor = row.destructive ? colors.red : colors.textPrimary;
    // STITCH-HANDOVER.md §3.2: each row's leading icon badge tint varies by
    // role, not a single primary/error split.
    final (Color badgeBg, Color badgeIconColor) = row.destructive
        ? (colors.errorContainer.withValues(alpha: 0.5), colors.red)
        : switch (row.tint) {
            FmListOptionTint.primary => (colors.surfaceContainer, colors.primary),
            FmListOptionTint.secondary => (
                colors.secondaryContainer.withValues(alpha: 0.4),
                colors.onSecondaryContainer,
              ),
            FmListOptionTint.tertiary => (colors.surfaceContainer, colors.tertiary),
          };
    final IconData? trailingIcon = row.destructive ? null : (row.trailingIcon ?? Icons.chevron_right);
    return InkWell(
      key: row.key,
      onTap: () => onSelect(row.onTap),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: <Widget>[
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(row.icon, size: 18, color: badgeIconColor),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          row.title,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: iconAndTitleColor,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (row.badge != null) ...<Widget>[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            row.badge!,
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              color: colors.onSecondaryContainer,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    row.description,
                    style: TextStyle(fontSize: 12, color: colors.textMuted),
                  ),
                ],
              ),
            ),
            if (trailingIcon != null) ...<Widget>[
              const SizedBox(width: 4),
              Icon(trailingIcon, size: 18, color: colors.textFaint),
            ],
          ],
        ),
      ),
    );
  }
}
