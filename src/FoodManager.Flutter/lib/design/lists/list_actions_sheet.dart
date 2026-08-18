// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s "LIST
// ACTIONS SHEET (double-tap a list)" block and its
// `openListActions`/`closeListActions`/`openDuplicateOptions`/
// `backFromDuplicateOptions`/`duplicateList`/`deleteList`/
// `leaveListFromActions`/`shareFromListActions`/`openVoiceFromListActions`
// handlers, cross-checked against `components/settings/
// SettingsRow.{jsx,prompt.md}` for the row primitive's general shape. Full
// extraction at `specs/008-design-system-component-library/extractions/
// ListActionsSheet.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Composes the shared `FmBottomSheet` shell (`overlays/
//   bottom_sheet_shell.dart`) but leaves its `onDone` null: this sheet has
//   two mutually-exclusive panels (main / duplicate sub-panel), each with
//   its *own* header (a fixed "Done" link vs. a "< Duplicate list"
//   back-header) rather than one shell-owned Done slot — see extraction
//   §8.
// - The action rows here have a leading icon (share/copy/trash/exit/mic),
//   unlike `SettingsRow.jsx`'s bare label+value/check row — the prototype
//   itself renders these with icons, so a private `_ActionRow` matching
//   the *prototype's* row anatomy is used instead of a literal port of
//   `SettingsRow.jsx`. Flagged for owner confirmation per the design
//   source's inventory (no dedicated icon-row component exists in
//   `components/`).
// - Delete/Leave/Share/Voice-assistance are exposed as plain optional
//   callbacks (`onDelete`/`onLeave`/`onShare`/`onVoiceAssistance`) invoked
//   directly, then the sheet closes — the caller owns any follow-up UI
//   (confirm dialogs, opening the separate Share sheet), exactly mirroring
//   how the pre-existing `lib/pages/list_actions_sheet.dart` already
//   handles delete/share/voice today. `onLeave` has no real backend yet
//   (extraction spec gap #1) — the row simply doesn't render when it's
//   left null, so callers that don't yet support leaving are unaffected.
// - Duplicate is the one real behavior change from the pre-existing
//   Flutter page: selecting a mode now calls `onDuplicate` **directly**
//   from the nested sub-panel and closes the whole sheet, rather than
//   popping a `'duplicate'` signal for the caller to open a second,
//   separate sheet. The underlying repository call is unchanged, only
//   which layer invokes it. See extraction spec §8/gap #2.
// - `FmDuplicateListOption` is this library's own enum (not the app's
//   `services/list_repository.dart` `DuplicateListMode`) — `lib/design`
//   must not depend on `lib/services`, matching every other component
//   here. Callers (e.g. `lib/pages/list_actions_sheet.dart`) map between
//   the two.
// - Icons are exact ported SVG paths (`CustomPainter`s below), matching
//   the prototype's stroke widths, per the spec's icon assumption — same
//   approach as `TopNavBar`/`ListRow`.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';
import '../overlays/bottom_sheet_shell.dart';

/// What `onDuplicate` copies onto the new list — mirrors the prototype's
/// `duplicateOptions` (`whole`/`unpurchased`/`purchased`/`empty`).
enum FmDuplicateListOption { whole, unpurchased, purchased, empty }

/// The list-actions sheet (double-tap a list on Lists Home): rename,
/// share, duplicate (nested sub-panel), delete/leave (owner-conditional),
/// and voice assistance. See
/// `specs/008-design-system-component-library/extractions/
/// ListActionsSheet.md` for the full anatomy/behavior extraction this
/// implements.
class FmListActionsSheet extends StatefulWidget {
  const FmListActionsSheet({
    required this.currentName,
    required this.isOwner,
    required this.onRename,
    required this.onDuplicate,
    this.onShare,
    this.onDelete,
    this.onLeave,
    this.voiceAssistanceLabel,
    this.onVoiceAssistance,
    super.key,
  });

  final String currentName;

  /// `!list.owner` in the prototype (the field is misleadingly named —
  /// see extraction spec §5). `true` shows Share/Delete/Voice assistance
  /// and hides Leave; `false` does the reverse. Duplicate is unconditional
  /// either way.
  final bool isOwner;

  /// Commits the (already-trimmed, non-empty) new name, then the sheet
  /// closes itself.
  final Future<void> Function(String name) onRename;

  /// Invoked directly when a duplicate mode is chosen in the sub-panel,
  /// then the sheet closes itself (see file header — the one real
  /// behavior change from the pre-existing page).
  final Future<void> Function(FmDuplicateListOption option) onDuplicate;

  /// Owner-only. `null` hides the "Share list" row.
  final VoidCallback? onShare;

  /// Owner-only. `null` hides the "Delete list" row.
  final VoidCallback? onDelete;

  /// Non-owner-only. `null` hides the "Leave list" row (no backend exists
  /// yet for this — see the file header).
  final VoidCallback? onLeave;

  /// Owner-only. `null` hides the "Voice assistance" row entirely,
  /// regardless of [onVoiceAssistance]. Lets a caller show a
  /// toggle-style label (e.g. "Set as Alexa voice list" /
  /// "Unlink Alexa voice list") in place of the prototype's generic
  /// "Voice assistance" label, matching the pre-existing page's own
  /// one-row-toggle behavior (see file header).
  final String? voiceAssistanceLabel;
  final VoidCallback? onVoiceAssistance;

  @override
  State<FmListActionsSheet> createState() => _FmListActionsSheetState();
}

class _FmListActionsSheetState extends State<FmListActionsSheet> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.currentName);
  bool _duplicateOpen = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// Passes the raw field text straight through to [widget.onRename] and
  /// relies on it to validate/throw (`ArgumentError` for empty/whitespace
  /// -only, matching `ListRepository.rename`'s own `validateListName`) —
  /// this sheet does not duplicate that validation itself, mirroring the
  /// pre-existing `lib/pages/list_actions_sheet.dart` widget's own
  /// try/catch exactly (FR-010: presentation-layer swap only, the
  /// validation contract with the caller is unchanged).
  Future<void> _commitRename() async {
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await widget.onRename(_nameController.text);
      if (!mounted) {
        return;
      }
      Navigator.of(context).maybePop();
    } on ArgumentError {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = 'Name cannot be empty.';
        _saving = false;
      });
    }
  }

  void _openDuplicate() => setState(() => _duplicateOpen = true);

  void _backFromDuplicate() => setState(() => _duplicateOpen = false);

  Future<void> _selectDuplicate(FmDuplicateListOption option) async {
    await widget.onDuplicate(option);
    if (!mounted) {
      return;
    }
    Navigator.of(context).maybePop();
  }

  void _invokeAndClose(VoidCallback? callback) {
    callback?.call();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    return FmBottomSheet(
      key: const Key('fm-list-actions-sheet'),
      child: _duplicateOpen ? _buildDuplicatePanel(context) : _buildMainPanel(context),
    );
  }

  Widget _buildMainPanel(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              key: const Key('fm-list-actions-done'),
              onTap: _saving ? null : _commitRename,
              child: Text(
                'Done',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: colors.green,
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              border: Border.all(color: colors.border),
              color: colors.canvas,
              borderRadius: BorderRadius.circular(6),
            ),
            child: TextField(
              key: const Key('fm-list-actions-name-field'),
              controller: _nameController,
              enabled: !_saving,
              maxLength: 20,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 15,
                color: colors.textHi,
              ),
              decoration: InputDecoration(
                isDense: true,
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'List name',
                hintStyle: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 15,
                  color: colors.textFaint,
                ),
              ),
              onSubmitted: (_) => _commitRename(),
            ),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(left: 20, right: 20, bottom: 8),
            child: Text(
              _error!,
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 13,
                color: colors.red,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: Column(
            children: <Widget>[
              if (widget.isOwner)
                _ActionRow(
                  key: const Key('fm-list-actions-share'),
                  label: 'Share list',
                  painter: _SharePainter(color: colors.textSecondary),
                  labelColor: colors.textPrimary,
                  onTap: () => _invokeAndClose(widget.onShare),
                ),
              _ActionRow(
                key: const Key('fm-list-actions-duplicate'),
                label: 'Duplicate list',
                painter: _DuplicatePainter(color: colors.textSecondary),
                labelColor: colors.textPrimary,
                onTap: _openDuplicate,
              ),
              if (widget.isOwner && widget.onDelete != null)
                _ActionRow(
                  key: const Key('fm-list-actions-delete'),
                  label: 'Delete list',
                  painter: _TrashPainter(color: colors.red),
                  labelColor: colors.red,
                  onTap: () => _invokeAndClose(widget.onDelete),
                ),
              if (!widget.isOwner && widget.onLeave != null)
                _ActionRow(
                  key: const Key('fm-list-actions-leave'),
                  label: 'Leave list',
                  painter: _LeavePainter(color: colors.red),
                  labelColor: colors.red,
                  onTap: () => _invokeAndClose(widget.onLeave),
                ),
              if (widget.isOwner && widget.voiceAssistanceLabel != null)
                _ActionRow(
                  key: const Key('fm-list-actions-voice'),
                  label: widget.voiceAssistanceLabel!,
                  painter: _MicPainter(color: colors.textSecondary),
                  labelColor: colors.textPrimary,
                  onTap: () => _invokeAndClose(widget.onVoiceAssistance),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDuplicatePanel(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    const List<(FmDuplicateListOption, String)> options = <(FmDuplicateListOption, String)>[
      (FmDuplicateListOption.whole, 'Whole list'),
      (FmDuplicateListOption.unpurchased, 'Unpurchased items'),
      (FmDuplicateListOption.purchased, 'Purchased items'),
      (FmDuplicateListOption.empty, 'Empty list'),
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
          child: Row(
            children: <Widget>[
              GestureDetector(
                key: const Key('fm-list-actions-duplicate-back'),
                onTap: _backFromDuplicate,
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CustomPaint(painter: _ChevronLeftPainter(color: colors.textSecondary)),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Duplicate list',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: colors.textHi,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            children: <Widget>[
              for (final (FmDuplicateListOption option, String label) in options)
                _DuplicateOptionRow(
                  key: Key('fm-list-actions-duplicate-${option.name}'),
                  label: label,
                  colors: colors,
                  onTap: () => _selectDuplicate(option),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.label,
    required this.painter,
    required this.labelColor,
    required this.onTap,
    super.key,
  });

  final String label;
  final CustomPainter painter;
  final Color labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.border, width: FmBorderWidth.divider)),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(width: 20, height: 20, child: CustomPaint(painter: painter)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: labelColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DuplicateOptionRow extends StatelessWidget {
  const _DuplicateOptionRow({
    required this.label,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final String label;
  final FmColorScheme colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.border, width: FmBorderWidth.divider)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              SizedBox(
                width: 18,
                height: 18,
                child: CustomPaint(painter: _ChevronRightPainter(color: colors.textFaint)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Share nodes" glyph — identical path data to `TopNavBar`'s share icon,
/// duplicated locally since that painter is private to its own file (same
/// precedent as `ListRow`'s badge painters).
class _SharePainter extends CustomPainter {
  const _SharePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);

    canvas
      ..drawCircle(pt(18, 5), 3 * s, paint)
      ..drawCircle(pt(6, 12), 3 * s, paint)
      ..drawCircle(pt(18, 19), 3 * s, paint)
      ..drawLine(pt(8.6, 10.6), pt(15.4, 6.8), paint)
      ..drawLine(pt(8.6, 13.4), pt(15.4, 17.2), paint);
  }

  @override
  bool shouldRepaint(_SharePainter oldDelegate) => oldDelegate.color != color;
}

/// Copy/duplicate glyph: `rect x9 y9 w12 h12 rx1` + `M5 15H4a1 1 0 0 1-1
/// -1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1`, 24x24 viewBox, `stroke-width:1.8`.
class _DuplicatePainter extends CustomPainter {
  const _DuplicatePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);
    Radius r(double v) => Radius.circular(v * s);

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(9 * s, 9 * s, 12 * s, 12 * s), Radius.circular(s)),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(5 * s, 15 * s)
        ..lineTo(4 * s, 15 * s)
        ..arcToPoint(pt(3, 14), radius: r(1), clockwise: false)
        ..lineTo(3 * s, 4 * s)
        ..arcToPoint(pt(4, 3), radius: r(1), clockwise: false)
        ..lineTo(14 * s, 3 * s)
        ..arcToPoint(pt(15, 4), radius: r(1), clockwise: false)
        ..lineTo(15 * s, 5 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_DuplicatePainter oldDelegate) => oldDelegate.color != color;
}

/// Trash glyph: `M3 6h18` + `M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2` +
/// `M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6`, 24x24 viewBox,
/// `stroke-width:1.8`.
class _TrashPainter extends CustomPainter {
  const _TrashPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);
    Radius r(double v) => Radius.circular(v * s);

    canvas.drawLine(pt(3, 6), pt(21, 6), paint);

    canvas.drawPath(
      Path()
        ..moveTo(8 * s, 6 * s)
        ..lineTo(8 * s, 4 * s)
        ..arcToPoint(pt(10, 2), radius: r(2), clockwise: true)
        ..lineTo(14 * s, 2 * s)
        ..arcToPoint(pt(16, 4), radius: r(2), clockwise: true)
        ..lineTo(16 * s, 6 * s),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(19 * s, 6 * s)
        ..lineTo(18 * s, 20 * s)
        ..arcToPoint(pt(16, 22), radius: r(2), clockwise: true)
        ..lineTo(8 * s, 22 * s)
        ..arcToPoint(pt(6, 20), radius: r(2), clockwise: true)
        ..lineTo(5 * s, 6 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_TrashPainter oldDelegate) => oldDelegate.color != color;
}

/// Door-exit glyph: `M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4` +
/// `M16 17l5-5-5-5` + `M21 12H9`, 24x24 viewBox, `stroke-width:1.8`.
class _LeavePainter extends CustomPainter {
  const _LeavePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);
    Radius r(double v) => Radius.circular(v * s);

    canvas.drawPath(
      Path()
        ..moveTo(9 * s, 21 * s)
        ..lineTo(5 * s, 21 * s)
        ..arcToPoint(pt(3, 19), radius: r(2), clockwise: true)
        ..lineTo(3 * s, 5 * s)
        ..arcToPoint(pt(5, 3), radius: r(2), clockwise: true)
        ..lineTo(9 * s, 3 * s),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(16 * s, 17 * s)
        ..lineTo(21 * s, 12 * s)
        ..lineTo(16 * s, 7 * s),
      paint,
    );

    canvas.drawLine(pt(21, 12), pt(9, 12), paint);
  }

  @override
  bool shouldRepaint(_LeavePainter oldDelegate) => oldDelegate.color != color;
}

/// Voice/mic glyph: capsule body (`M12 2a3 3 0 0 0-3 3v6a3 3 0 0 0 6
/// 0V5a3 3 0 0 0-3-3z`, approximated as a stadium `RRect` since the source
/// path is a single closed shape whose corner radius equals half its
/// width) + stand arc `M19 10v1a7 7 0 0 1-14 0v-1` + `M12 18v4` + `M8 22h8`,
/// 24x24 viewBox, `stroke-width:1.8`.
class _MicPainter extends CustomPainter {
  const _MicPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    Offset pt(double x, double y) => Offset(x * s, y * s);
    Radius r(double v) => Radius.circular(v * s);

    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(9 * s, 2 * s, 6 * s, 12 * s), Radius.circular(3 * s)),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(19 * s, 10 * s)
        ..lineTo(19 * s, 11 * s)
        ..arcToPoint(pt(5, 11), radius: r(7), clockwise: true)
        ..lineTo(5 * s, 10 * s),
      paint,
    );

    canvas.drawLine(pt(12, 18), pt(12, 22), paint);
    canvas.drawLine(pt(8, 22), pt(16, 22), paint);
  }

  @override
  bool shouldRepaint(_MicPainter oldDelegate) => oldDelegate.color != color;
}

/// `M15 18l-6-6 6-6`, 24x24 viewBox, `stroke-width:2`.
class _ChevronLeftPainter extends CustomPainter {
  const _ChevronLeftPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    canvas.drawPath(
      Path()
        ..moveTo(15 * s, 18 * s)
        ..lineTo(9 * s, 12 * s)
        ..lineTo(15 * s, 6 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ChevronLeftPainter oldDelegate) => oldDelegate.color != color;
}

/// `M9 6l6 6-6 6`, 24x24 viewBox, `stroke-width:1.8`.
class _ChevronRightPainter extends CustomPainter {
  const _ChevronRightPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * size.width / 24
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final double s = size.width / 24;
    canvas.drawPath(
      Path()
        ..moveTo(9 * s, 6 * s)
        ..lineTo(15 * s, 12 * s)
        ..lineTo(9 * s, 18 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ChevronRightPainter oldDelegate) => oldDelegate.color != color;
}
