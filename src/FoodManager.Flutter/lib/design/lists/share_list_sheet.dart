// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s "SHARE
// SHEET" block and its `openShareSheet`/`closeShareSheet`/
// `generateShareCode`/`onShareForNameInput`/`onCodeShareOptionClick`/
// `onShareSheetDragDown|Move|Up|Cancel` handlers, cross-checked against
// `components/overlays/BottomSheet.{jsx,prompt.md}` (shared shell, already
// used by `ListActionsSheet`). Full extraction at
// `specs/008-design-system-component-library/extractions/
// ShareListSheet.md`, read 2026-08-15.
//
// Translation decisions (full trace in the extraction spec):
// - Composes the shared `FmBottomSheet` shell but leaves its `onDone` null
//   (same reasoning as `FmListActionsSheet`): this sheet's header needs a
//   title *and* a Done link on one row, which the shell's fixed Done-only
//   slot doesn't offer — see extraction §8.
// - The prototype's `generateShareCode` is a synchronous client-side random
//   number with no name guard, no loading/failure state, and no real send.
//   This component instead exposes [generateCode] as an async callback
//   (`Future<String> Function(String name)`) so the real
//   `InviteService.generateInvite` call — already wired in the pre-existing
//   `lib/pages/share_list_sheet.dart` — plugs in unchanged; loading/failure
//   states around it are preserved from that existing page (extraction §2,
//   §5).
// - Share-via is exposed as three fixed, separately-named callbacks
//   (`onShareText`/`onShareWhatsApp`/`onCopyCode`) rather than a
//   caller-supplied list, matching the prototype's own fixed three options
//   (extraction §1) and the `FmListActionsSheet` precedent of explicit
//   named callbacks over generic lists. `onCopyCode` additionally drives a
//   local 2s "Copied" confirmation (unchanged from the pre-existing page's
//   own `_codeCopied` timer) — that UI feedback is presentation state, so
//   it lives in this widget rather than being pushed onto the caller.
// - The code reveal (placeholder dashes -> real code) is driven by one
//   `AnimationController.forward(from: 0)` (350ms, [FmMotion.codeReveal])
//   the instant [generateCode] resolves, animating both color
//   (checkboxIdleBorder -> yellow) and scale (0.94 -> 1.0) together — the
//   prototype stages this behind a double `requestAnimationFrame` purely to
//   dodge a browser reflow-collapse quirk that has no Flutter equivalent
//   (extraction §2), so that staging isn't ported.
// - Icons are exact ported SVG paths (`CustomPainter`s below), matching the
//   prototype's stroke widths — same approach as `ListActionsSheet`/
//   `TopNavBar`/`ListRow`. `--fm-number-hero` is ported onto
//   `FmTypography.shareCodeDisplay` (color applied per-state by this
//   widget) rather than kept as a private style class, per extraction §8.
// - JetBrains Mono Bold is still not bundled (only Regular ships) — the code
//   display's `w700` request is Skia-synthesized, not a real bold face; see
//   `FmTypography.shareCodeDisplay`'s doc comment and extraction Gaps §1.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../overlays/bottom_sheet_shell.dart';
import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/typography.dart';

/// The share-list sheet ("Share list" row on `FmListActionsSheet`, owner
/// only, or the shopping-list screen's top-nav share action): collects a
/// required label for whoever will redeem the code, generates a single-use
/// share code, and — once generated — offers Text/WhatsApp/Copy actions.
/// See `specs/008-design-system-component-library/extractions/
/// ShareListSheet.md` for the full anatomy/behavior extraction this
/// implements.
class FmShareListSheet extends StatefulWidget {
  const FmShareListSheet({
    required this.generateCode,
    this.onShareText,
    this.onShareWhatsApp,
    this.onCopyCode,
    this.expiryCaption = 'Expires in 1 hour.',
    super.key,
  });

  /// Generates a fresh share code for [name] (the trimmed, non-empty name
  /// field value) — plugs directly into `InviteService.generateInvite`'s
  /// existing signature (mapped to just the code string by the caller).
  /// Thrown errors surface the retry state (extraction §2).
  final Future<String> Function(String name) generateCode;

  /// Invoked with `('Text', code)` when the "Text" share-via option is
  /// tapped (only shown once a code exists). `null` still renders the row
  /// (matching the prototype, which always shows all three) but taps no-op.
  final void Function(String label, String code)? onShareText;

  /// Invoked with `('WhatsApp', code)` when "WhatsApp" is tapped.
  final void Function(String label, String code)? onShareWhatsApp;

  /// Invoked with the code when "Copy text" is tapped. This widget then
  /// shows its own 2s "Copied" confirmation regardless of what the callback
  /// does (presentation state, see file header).
  final void Function(String code)? onCopyCode;

  /// Caption under the code box once generated. Left as a literal string
  /// (not derived from a real expiry) per the pre-existing page's own
  /// behavior — see extraction Gaps §4.
  final String expiryCaption;

  @override
  State<FmShareListSheet> createState() => _FmShareListSheetState();
}

class _FmShareListSheetState extends State<FmShareListSheet> with SingleTickerProviderStateMixin {
  final TextEditingController _nameController = TextEditingController();
  late final AnimationController _revealController;
  String? _code;
  bool _loading = false;
  bool _failed = false;
  bool _copied = false;
  Timer? _copiedResetTimer;

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(vsync: this, duration: FmMotion.codeReveal);
    _nameController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _revealController.dispose();
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  bool get _hasCode => _code != null;

  Future<void> _generate() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty || _loading || _hasCode) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final String code = await widget.generateCode(name);
      if (!mounted) {
        return;
      }
      setState(() {
        _code = code;
        _loading = false;
      });
      unawaited(_revealController.forward(from: 0));
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _copy() {
    final String? code = _code;
    if (code == null) {
      return;
    }
    widget.onCopyCode?.call(code);
    setState(() => _copied = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FmBottomSheet(
      key: const Key('fm-share-list-sheet'),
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
                'Share list',
                style: TextStyle(
                  fontFamily: FmTypography.bodyFontFamily,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colors.textHi,
                ),
              ),
              GestureDetector(
                key: const Key('fm-share-list-done'),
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
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Text(
            'Generate a code and share it with the person you want to give access to this list',
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 13,
              height: 1.5,
              color: colors.textMuted,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _fieldLabel(colors, 'Generate code for:'),
              const SizedBox(height: 6),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(child: _nameField(colors)),
                  const SizedBox(width: 10),
                  _generateButton(colors),
                ],
              ),
              const SizedBox(height: 20),
              _codeBox(colors),
              if (_hasCode) ...<Widget>[
                const SizedBox(height: 16),
                _shareRow(colors),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _fieldLabel(FmColorScheme colors, String text) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontFamily: FmTypography.bodyFontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: colors.textMuted,
      ),
    );
  }

  Widget _nameField(FmColorScheme colors) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(6),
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
          color: _hasCode ? colors.textMuted : colors.textHi,
        ),
        decoration: InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: 'Name',
          hintStyle: TextStyle(
            fontFamily: FmTypography.bodyFontFamily,
            fontSize: 15,
            color: colors.textMuted,
          ),
        ),
      ),
    );
  }

  Widget _generateButton(FmColorScheme colors) {
    final bool enabled = !_hasCode && !_loading && _nameController.text.trim().isNotEmpty;
    return SizedBox(
      width: 46,
      height: 46,
      child: Material(
        color: enabled ? colors.green : colors.green.withValues(alpha: 0.4),
        shape: const CircleBorder(),
        child: InkWell(
          key: const Key('fm-share-list-generate'),
          customBorder: const CircleBorder(),
          onTap: enabled ? _generate : null,
          child: Center(
            child: _loading
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: colors.checkGlyph),
                  )
                : SizedBox(
                    width: 20,
                    height: 20,
                    child: CustomPaint(painter: _RefreshPainter(color: colors.checkGlyph)),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _codeBox(FmColorScheme colors) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _fieldLabel(colors, 'Share code'),
          const SizedBox(height: 6),
          if (_failed) _failureState(colors) else _codeDisplay(colors),
          if (_hasCode && !_failed) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              widget.expiryCaption,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: FmTypography.bodyFontFamily,
                fontSize: 13,
                color: colors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _failureState(FmColorScheme colors) {
    return Column(
      children: <Widget>[
        Text(
          'Could not generate a code. Check your connection and try again.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: FmTypography.bodyFontFamily,
            fontSize: 14,
            color: colors.red,
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          key: const Key('fm-share-list-retry'),
          onTap: _generate,
          child: Text(
            'Try again',
            style: TextStyle(
              fontFamily: FmTypography.bodyFontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.green,
            ),
          ),
        ),
      ],
    );
  }

  Widget _codeDisplay(FmColorScheme colors) {
    if (!_hasCode) {
      return Transform.scale(
        scale: 0.94,
        child: Text(
          '– – – – –',
          key: const Key('fm-share-list-code-placeholder'),
          style: FmTypography.shareCodeDisplay.copyWith(color: colors.checkboxIdleBorder),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _revealController,
      builder: (BuildContext context, Widget? child) {
        final double t = FmMotion.codeRevealCurve.transform(_revealController.value);
        final Color color = Color.lerp(colors.checkboxIdleBorder, colors.yellow, t) ?? colors.yellow;
        final double scale = 0.94 + (0.06 * t);
        return Transform.scale(
          scale: scale,
          child: Semantics(
            label: _code!.split('').join(' '),
            excludeSemantics: true,
            child: Text(
              _code!,
              key: const Key('fm-share-list-code'),
              style: FmTypography.shareCodeDisplay.copyWith(color: color),
            ),
          ),
        );
      },
    );
  }

  Widget _shareRow(FmColorScheme colors) {
    final String code = _code!;
    return Row(
      key: const Key('fm-share-list-share-row'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        _ShareOption(
          key: const Key('fm-share-list-share-text'),
          label: 'Text',
          painter: _MessagePainter(color: colors.textPrimary),
          colors: colors,
          onTap: () => widget.onShareText?.call('Text', code),
        ),
        _ShareOption(
          key: const Key('fm-share-list-share-whatsapp'),
          label: 'WhatsApp',
          painter: _WhatsAppPainter(color: colors.green),
          colors: colors,
          onTap: () => widget.onShareWhatsApp?.call('WhatsApp', code),
        ),
        _ShareOption(
          key: const Key('fm-share-list-copy'),
          label: _copied ? 'Copied' : 'Copy text',
          painter: _copied ? _CheckPainter(color: colors.green) : _CopyPainter(color: colors.textPrimary),
          colors: colors,
          active: _copied,
          onTap: _copy,
        ),
      ],
    );
  }
}

class _ShareOption extends StatelessWidget {
  const _ShareOption({
    required this.label,
    required this.painter,
    required this.colors,
    required this.onTap,
    this.active = false,
    super.key,
  });

  final String label;
  final CustomPainter painter;
  final FmColorScheme colors;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    shape: BoxShape.circle,
                    border: Border.all(color: active ? colors.green : colors.border),
                  ),
                  child: Center(
                    child: SizedBox(width: 20, height: 20, child: CustomPaint(painter: painter)),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: FmTypography.bodyFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: active ? colors.green : colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Refresh/generate glyph: `M21 12a9 9 0 1 1-2.6-6.36` + `M21 3v6h-6`,
/// 24x24 viewBox, `stroke-width:2`.
class _RefreshPainter extends CustomPainter {
  const _RefreshPainter({required this.color});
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

    canvas.drawArc(
      Rect.fromCircle(center: Offset(12 * s, 12 * s), radius: 9 * s),
      -1.75,
      4.9,
      false,
      paint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(21 * s, 3 * s)
        ..lineTo(21 * s, 9 * s)
        ..lineTo(15 * s, 9 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_RefreshPainter oldDelegate) => oldDelegate.color != color;
}

/// Message-bubble ("Text") glyph: `M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1
/// 2-2h14a2 2 0 0 1 2 2z`, 24x24 viewBox, `stroke-width:1.8`.
class _MessagePainter extends CustomPainter {
  const _MessagePainter({required this.color});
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
        ..moveTo(21 * s, 15 * s)
        ..arcToPoint(pt(19, 17), radius: r(2), clockwise: true)
        ..lineTo(7 * s, 17 * s)
        ..lineTo(3 * s, 21 * s)
        ..lineTo(3 * s, 5 * s)
        ..arcToPoint(pt(5, 3), radius: r(2), clockwise: true)
        ..lineTo(19 * s, 3 * s)
        ..arcToPoint(pt(21, 5), radius: r(2), clockwise: true)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_MessagePainter oldDelegate) => oldDelegate.color != color;
}

/// WhatsApp glyph: `M21 11.5a8.4 8.4 0 0 1-13.2 6.9L3 20l1.7-4.6A8.4 8.4 0
/// 0 1 21 11.5z`, 24x24 viewBox, `stroke-width:1.8`.
class _WhatsAppPainter extends CustomPainter {
  const _WhatsAppPainter({required this.color});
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
        ..moveTo(21 * s, 11.5 * s)
        ..arcToPoint(Offset(7.8 * s, 18.4 * s), radius: Radius.circular(8.4 * s), clockwise: true)
        ..lineTo(3 * s, 20 * s)
        ..lineTo(4.7 * s, 15.4 * s)
        ..arcToPoint(Offset(21 * s, 11.5 * s), radius: Radius.circular(8.4 * s), clockwise: true)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_WhatsAppPainter oldDelegate) => oldDelegate.color != color;
}

/// Copy glyph: `rect x9 y9 w12 h12 rx2` + `M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0
/// 1 2-2h9a2 2 0 0 1 2 2v1`, 24x24 viewBox, `stroke-width:1.8`.
class _CopyPainter extends CustomPainter {
  const _CopyPainter({required this.color});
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
      RRect.fromRectAndRadius(Rect.fromLTWH(9 * s, 9 * s, 12 * s, 12 * s), Radius.circular(2 * s)),
      paint,
    );

    canvas.drawPath(
      Path()
        ..moveTo(5 * s, 15 * s)
        ..lineTo(4 * s, 15 * s)
        ..arcToPoint(pt(2, 13), radius: r(2), clockwise: false)
        ..lineTo(2 * s, 4 * s)
        ..arcToPoint(pt(4, 2), radius: r(2), clockwise: false)
        ..lineTo(13 * s, 2 * s)
        ..arcToPoint(pt(15, 4), radius: r(2), clockwise: false)
        ..lineTo(15 * s, 5 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CopyPainter oldDelegate) => oldDelegate.color != color;
}

/// Checkmark glyph shown in place of the copy icon once copied —
/// `M20 6 9 17l-5-5`, 24x24 viewBox, `stroke-width:2` (not a prototype
/// element; matches the pre-existing page's own "copied" affordance).
class _CheckPainter extends CustomPainter {
  const _CheckPainter({required this.color});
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
        ..moveTo(20 * s, 6 * s)
        ..lineTo(9 * s, 17 * s)
        ..lineTo(4 * s, 12 * s),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) => oldDelegate.color != color;
}
