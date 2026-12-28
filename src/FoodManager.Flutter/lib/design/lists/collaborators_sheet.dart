// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s "SHARED
// WITH SHEET" block and its `openCollabSheet`/`closeCollabSheet`/
// `onCollabBackdropClick`/`onCollabSheetDrag{Down,Move,Up,Cancel}`/
// `collabPeopleView`/`askRemovePerson` handlers, plus the shared `CONFIRM
// REMOVE PERSON` dialog this sheet triggers (already fully specified in
// `ConfirmDialogs.md`). No `components/` `.prompt.md` entry exists for this
// element (same "no inventory entry" fallback `ConfirmDialogs.md` used).
// Full extraction at `specs/008-design-system-component-library/
// extractions/CollaboratorsSheet.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Composes the shared `FmBottomSheet` shell but leaves its `onDone` null,
//   same reasoning as `FmShareListSheet`/`FmListActionsSheet`: this sheet's
//   header needs a title *and* a Done link on one row, which the shell's
//   fixed Done-only slot doesn't offer (extraction §1/§8).
// - `people`/`onRemovePerson` are caller-owned: this widget knows nothing
//   about which list is open or how `sharedWith` is persisted, mirroring
//   how `FmShareListSheet` doesn't know about `InviteService`. `Future<void>
//   Function(FmCollaboratorPerson)` is async (unlike the prototype's own
//   synchronous removal) so a real service call can complete before the
//   caller drops the row — same async-callback precedent as
//   `FmShareListSheet.generateCode` (extraction §8).
// - Remove taps a confirm dialog first (`showFmConfirmDialog`, not a
//   bespoke one) — the "Collaborators sheet's per-person Remove row" call
//   site `ConfirmDialogs.md` §8 flagged as not yet existing. Per that
//   extraction's §7 finding, removal fires no toast at all — this widget
//   does nothing beyond the row disappearing once `onRemovePerson`
//   resolves.
// - Every person row renders the same generic person-glyph avatar — no
//   per-person avatar/initials exists to trace in the prototype's mock
//   data (extraction §1, translation decision 2).
// - No dedicated empty-state widget/copy: an empty `people` list renders
//   just the header with zero rows below, matching the prototype's own
//   "nothing special" behavior when reached by removing the last person
//   in-place while the sheet stays open (extraction §2, translation
//   decision 3).
library;

import 'package:flutter/material.dart';

import '../overlays/bottom_sheet_shell.dart';
import '../overlays/shared_list_dialogs.dart';
import '../tokens/colors.dart';
import '../tokens/typography.dart';

/// One row's worth of data: a member a list has been shared with. Plain
/// value type — this design-system component owns no persistence or
/// identity beyond what the caller supplies.
///
/// Spec 016 reshape: the server holds no email/name for a member, only an
/// owner-assigned [label] (set at invite time) plus [isOwner]/[joinedAt] —
/// so that's all this row can show (FR-003).
@immutable
class FmCollaboratorPerson {
  const FmCollaboratorPerson({
    required this.id,
    required this.label,
    required this.isOwner,
    required this.joinedAt,
    this.isYou = false,
  });

  /// The server's member id (random; a cache written before member ids holds the device id).
  final String id;

  /// The server says this row is the caller's own membership.
  final bool isYou;

  /// Whether this row is the viewer's own.
  bool isViewer(String viewerDeviceId) => isYou || id == viewerDeviceId;

  final String label;
  final bool isOwner;
  final DateTime joinedAt;
}

/// The "Shared with" sheet ("collaborators" icon in the shopping-list
/// top-nav, or a shared list's badge on the lists-home row): lists everyone
/// a list is currently shared with, with a per-row remove action that opens
/// a confirmation before actually removing anyone. See
/// `specs/008-design-system-component-library/extractions/
/// CollaboratorsSheet.md` for the full anatomy/behavior extraction this
/// implements.
class FmCollaboratorsSheet extends StatelessWidget {
  const FmCollaboratorsSheet({
    required this.people,
    required this.viewerDeviceId,
    required this.viewerIsOwner,
    required this.onRemovePerson,
    required this.onLeave,
    this.listName,
    super.key,
  });

  /// Names the list in the leave confirmation.
  final String? listName;

  /// Everyone the list is currently shared with, in display order.
  final List<FmCollaboratorPerson> people;

  /// The device viewing this sheet — decides whether a given row shows the
  /// owner's "remove" action or the viewer's own "leave" action (spec 016,
  /// FR-004/FR-005: owner-only removes others, any member can remove
  /// themselves).
  final String viewerDeviceId;

  /// Whether [viewerDeviceId] is this list's owner.
  final bool viewerIsOwner;

  /// Invoked once the owner confirms removing [person] (after
  /// the confirmation resolves `true`). Awaited before this widget
  /// considers the removal complete — the caller is responsible for
  /// actually dropping [person] from its own list (this widget re-renders
  /// from whatever [people] it's next given, mirroring the prototype's own
  /// live-derived `collabPeopleView`).
  final Future<void> Function(FmCollaboratorPerson person) onRemovePerson;

  /// Invoked once the viewer confirms leaving the list themselves — only
  /// ever called with the row matching [viewerDeviceId].
  final Future<void> Function(FmCollaboratorPerson person) onLeave;

  Future<void> _askRemove(BuildContext context, FmCollaboratorPerson person) async {
    if (!await showFmRemovePersonDialog(context, name: person.label)) {
      return;
    }
    await onRemovePerson(person);
  }

  Future<void> _askLeave(BuildContext context, FmCollaboratorPerson person) async {
    if (!await showFmLeaveListDialog(context, listName: listName)) {
      return;
    }
    await onLeave(person);
  }

  @override
  Widget build(BuildContext context) {
    return FmBottomSheet(
      key: const Key('fm-collaborators-sheet'),
      child: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                'Shared with',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textHi,
                ),
              ),
              GestureDetector(
                key: const Key('fm-collaborators-sheet-done'),
                onTap: () => Navigator.of(context).maybePop(),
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
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final FmCollaboratorPerson person in people)
                _PersonRow(
                  key: Key('fm-collaborators-sheet-row-${person.id}'),
                  person: person,
                  colors: colors,
                  onRemove: viewerIsOwner && !person.isViewer(viewerDeviceId)
                      ? () => _askRemove(context, person)
                      : null,
                  onLeave: !viewerIsOwner && person.isViewer(viewerDeviceId)
                      ? () => _askLeave(context, person)
                      : null,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

const List<String> _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _formatJoinedAt(DateTime joinedAt) => 'Joined ${_months[joinedAt.month - 1]} ${joinedAt.day}, ${joinedAt.year}';

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.person,
    required this.colors,
    required this.onRemove,
    required this.onLeave,
    super.key,
  });

  final FmCollaboratorPerson person;
  final FmColorScheme colors;

  /// Shown (as a remove icon) only when the viewer is the owner and this
  /// isn't their own row. `null` hides the action entirely.
  final VoidCallback? onRemove;

  /// Shown (as a "Leave" text action) only on the viewer's own row when
  /// they are not the owner. `null` hides the action entirely.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0),
      child: Material(
        color: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colors.canvas,
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.border),
                ),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CustomPaint(painter: _PersonPainter(color: colors.textSecondary)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            person.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (person.isOwner) ...<Widget>[
                          const SizedBox(width: 6),
                          Text(
                            'Owner',
                            style: TextStyle(
                              fontFamily: FmTypography.bodyFontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      _formatJoinedAt(person.joinedAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: FmTypography.bodyFontFamily,
                        fontSize: 12,
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onRemove != null)
                SizedBox(
                  width: 36,
                  height: 36,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      key: Key('fm-collaborators-sheet-remove-${person.id}'),
                      customBorder: const CircleBorder(),
                      onTap: onRemove,
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CustomPaint(painter: _TrashPainter(color: colors.textMuted)),
                        ),
                      ),
                    ),
                  ),
                ),
              if (onLeave != null)
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: Key('fm-collaborators-sheet-leave-${person.id}'),
                    onTap: onLeave,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                      child: Text(
                        'Leave',
                        style: TextStyle(
                          fontFamily: FmTypography.bodyFontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.red,
                        ),
                      ),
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

/// Generic person avatar glyph: `M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2`
/// + `circle cx12 cy7 r4`, 24x24 viewBox, `stroke-width:1.8`.
class _PersonPainter extends CustomPainter {
  const _PersonPainter({required this.color});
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
        ..moveTo(20 * s, 21 * s)
        ..lineTo(20 * s, 19 * s)
        ..cubicTo(20 * s, 16.79 * s, 18.21 * s, 15 * s, 16 * s, 15 * s)
        ..lineTo(8 * s, 15 * s)
        ..cubicTo(5.79 * s, 15 * s, 4 * s, 16.79 * s, 4 * s, 19 * s)
        ..lineTo(4 * s, 21 * s),
      paint,
    );
    canvas.drawCircle(Offset(12 * s, 7 * s), 4 * s, paint);
  }

  @override
  bool shouldRepaint(_PersonPainter oldDelegate) => oldDelegate.color != color;
}

/// Remove-row trash-can glyph: `M3 6h18` + `M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1
/// 2 2v2` + `M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6`, 24x24 viewBox,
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
