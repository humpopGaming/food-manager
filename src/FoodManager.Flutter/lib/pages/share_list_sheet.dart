import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/invite_service.dart';
import '../theme.dart';

/// Bottom sheet shown from "Share list" — first collects a required
/// owner-assigned name for whoever will redeem the code (FR-029), then
/// generates a single-use invite (FR-001) and displays its 5-digit code (no
/// deep-link/URL, Clarifications Q3), mirroring `EditItemSheet`'s sheet
/// pattern.
///
/// Visual spec: share-list-sheet design (native-app pixel spec) — this app is
/// Flutter, not Jetpack Compose, so widgets/animations below are the closest
/// Flutter equivalent of that spec's intent rather than a literal port.
/// Deviations agreed with the spec owner: no new top-app-bar entry point (the
/// existing overflow-sheet trigger is unchanged); "Copy link" renamed to
/// "Copy code" (this app never had a shareable URL — Clarifications Q3);
/// custom 80dp-threshold drag-to-dismiss physics not built, sheet uses
/// Flutter's standard modal-bottom-sheet drag-to-dismiss instead; Inter and
/// JetBrains Mono Bold aren't bundled in this repo yet, so this sheet falls
/// back to the app's default font (Roboto) and the existing JetBrainsMono
/// Regular face (synthesized bold) until real font files are added.
Future<void> showShareListSheet(
  BuildContext context, {
  required Future<InviteResult> Function(String inviteeLabel) generateInvite,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C000000),
    isScrollControlled: true,
    builder: (_) => ShareListSheet(generateInvite: generateInvite),
  );
}

class ShareListSheet extends StatefulWidget {
  const ShareListSheet({required this.generateInvite, super.key});

  final Future<InviteResult> Function(String inviteeLabel) generateInvite;

  @override
  State<ShareListSheet> createState() => _ShareListSheetState();
}

class _ShareListSheetState extends State<ShareListSheet> with SingleTickerProviderStateMixin {
  final TextEditingController _labelController = TextEditingController();
  late final AnimationController _revealController;
  InviteResult? _result;
  bool _loading = false;
  bool _failed = false;
  bool _codeCopied = false;
  Timer? _copiedResetTimer;

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
  }

  @override
  void dispose() {
    _labelController.dispose();
    _revealController.dispose();
    _copiedResetTimer?.cancel();
    super.dispose();
  }

  Future<void> _generate() async {
    final String label = _labelController.text.trim();
    if (label.isEmpty || _loading) {
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final InviteResult result = await widget.generateInvite(label);
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
      });
      unawaited(_revealController.forward(from: 0));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  void _shareVia(String label) {
    final InviteResult? result = _result;
    if (result == null) return;
    unawaited(SharePlus.instance.share(
      ShareParams(text: 'Join my Food Manager list — use code ${result.inviteCode} to join.'),
    ));
    _showConfirmation('Code shared via $label');
  }

  void _copyCode() {
    final InviteResult? result = _result;
    if (result == null) return;
    unawaited(Clipboard.setData(ClipboardData(text: result.inviteCode)));
    setState(() => _codeCopied = true);
    _copiedResetTimer?.cancel();
    _copiedResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _codeCopied = false);
    });
  }

  void _showConfirmation(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final bool hasCode = _result != null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Semantics(
        label: 'Share list',
        container: true,
        child: Container(
          decoration: const BoxDecoration(
            color: ShareSheetColors.surfaceSheet,
            border: Border(top: BorderSide(color: ShareSheetColors.borderHairline)),
            borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _dragHandleRow(),
              _headerRow(),
              _bodyCaption(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _fieldLabel('Generate code for:'),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(child: _nameField(hasCode)),
                        const SizedBox(width: 10),
                        _generateButton(hasCode),
                      ],
                    ),
                    const SizedBox(height: 20),
                    _codeBox(hasCode),
                    if (hasCode) ...<Widget>[
                      const SizedBox(height: 16),
                      _shareOptionsRow(),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dragHandleRow() {
    return Semantics(
      onDismiss: () => Navigator.of(context).pop(),
      child: Container(
        height: 18,
        alignment: Alignment.center,
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(color: ShareSheetColors.handleFill, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    );
  }

  Widget _headerRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          const Text('Share list', style: ShareSheetType.sheetTitle),
          GestureDetector(
            onTap: () => Navigator.of(context).pop(),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('Done', style: ShareSheetType.actionLabel),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bodyCaption() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Text(
        "Generate a single-use code so someone else can join this list.",
        style: ShareSheetType.bodyCaption,
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(text.toUpperCase(), style: ShareSheetType.fieldLabel);
  }

  Widget _nameField(bool locked) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: ShareSheetColors.surfaceSunken,
        border: Border.all(color: ShareSheetColors.borderHairline),
        borderRadius: BorderRadius.circular(6),
      ),
      alignment: Alignment.centerLeft,
      child: TextField(
        key: const Key('inviteeLabelField'),
        controller: _labelController,
        enabled: !locked,
        readOnly: locked,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _generate(),
        textInputAction: TextInputAction.done,
        style: TextStyle(
          fontSize: 15,
          height: 18 / 15,
          color: locked ? ShareSheetColors.textMuted : ShareSheetColors.textPrimary,
        ),
        decoration: const InputDecoration(
          isCollapsed: true,
          border: InputBorder.none,
          hintText: 'Name',
          hintStyle: TextStyle(color: ShareSheetColors.textMuted, fontSize: 15),
        ),
      ),
    );
  }

  Widget _generateButton(bool hasCode) {
    final bool enabled = !hasCode && !_loading && _labelController.text.trim().isNotEmpty;
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        key: const Key('generateButton'),
        onPressed: enabled ? _generate : null,
        tooltip: 'Generate code',
        style: IconButton.styleFrom(
          shape: const CircleBorder(),
          backgroundColor: ShareSheetColors.accentGreen,
          disabledBackgroundColor: ShareSheetColors.accentGreen.withValues(alpha: 0.4),
          fixedSize: const Size(46, 46),
        ),
        icon: _loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: ShareSheetColors.accentGreenOn),
              )
            : const Icon(Icons.ios_share, size: 20, color: ShareSheetColors.accentGreenOn),
      ),
    );
  }

  Widget _codeBox(bool hasCode) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: ShareSheetColors.surfaceSunken,
        border: Border.all(color: ShareSheetColors.borderHairline),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _fieldLabel('Share code'),
          const SizedBox(height: 6),
          if (_failed)
            Column(
              children: <Widget>[
                const Text(
                  'Could not generate an invite. Check your connection and try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.danger, fontSize: 14),
                ),
                const SizedBox(height: 12),
                TextButton(onPressed: _generate, child: const Text('Try again')),
              ],
            )
          else if (hasCode)
            Column(
              children: <Widget>[
                AnimatedBuilder(
                  animation: _revealController,
                  builder: (BuildContext context, Widget? child) {
                    final Color color = Color.lerp(
                          ShareSheetColors.handleFill,
                          ShareSheetColors.brandYellow,
                          _revealController.value,
                        ) ??
                        ShareSheetColors.brandYellow;
                    final double scale = 0.94 + (0.06 * _revealController.value);
                    return Transform.scale(
                      scale: scale,
                      child: Semantics(
                        label: _result!.inviteCode.split('').join(' '),
                        excludeSemantics: true,
                        child: Text(_result!.inviteCode, style: ShareSheetType.codeDisplay.copyWith(color: color)),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 8),
                const Text(
                  'Enter this code on another device to share this list.\nExpires in 1 hour.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ShareSheetColors.textMuted, fontSize: 13),
                ),
              ],
            )
          else
            Transform.scale(
              scale: 0.94,
              child: const Text('– – – – –', style: ShareSheetType.codeDisplay),
            ),
        ],
      ),
    );
  }

  Widget _shareOptionsRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        _shareOption(icon: Icons.sms_outlined, label: 'Text', onTap: () => _shareVia('Text')),
        _shareOption(icon: Icons.chat_bubble_outline, label: 'WhatsApp', onTap: () => _shareVia('WhatsApp')),
        _shareOption(
          key: const Key('copyCodeOption'),
          icon: Icons.copy_outlined,
          label: 'Copy code',
          onTap: _copyCode,
          active: _codeCopied,
          activeIcon: Icons.check,
          activeLabel: 'Copied',
        ),
      ],
    );
  }

  Widget _shareOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Key? key,
    bool active = false,
    IconData? activeIcon,
    String? activeLabel,
  }) {
    final Color iconColor = active ? ShareSheetColors.accentGreen : ShareSheetColors.textOption;
    return Expanded(
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: ShareSheetColors.surfaceSunken,
                  shape: BoxShape.circle,
                  border: Border.all(color: active ? ShareSheetColors.accentGreen : ShareSheetColors.borderHairline),
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    transitionBuilder: (Widget child, Animation<double> animation) =>
                        ScaleTransition(scale: animation, child: child),
                    child: Icon(
                      active ? (activeIcon ?? icon) : icon,
                      key: ValueKey<bool>(active),
                      size: 20,
                      color: iconColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                active ? (activeLabel ?? label) : label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: active ? ShareSheetType.optionLabel.copyWith(color: ShareSheetColors.accentGreen) : ShareSheetType.optionLabel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// App-surface tokens local to this sheet — deliberately not sourced from
/// `Theme.of(context).colorScheme` (see spec: dedicated colors, not the
/// app-wide Material palette), even where a value happens to coincide with
/// an [AppColors] constant.
class ShareSheetColors {
  ShareSheetColors._();

  static const Color surfaceSheet = Color(0xFF1E2329);
  static const Color surfaceSunken = Color(0xFF0B0E11);
  static const Color borderHairline = Color(0xFF2B3139);
  static const Color handleFill = Color(0xFF3A4048);
  static const Color textPrimary = Color(0xFFFFFFFF);
  static const Color textMuted = Color(0xFF707A8A);
  static const Color textFaint = Color(0xFF9AA3AF);
  static const Color textOption = Color(0xFFEAECEF);
  static const Color accentGreen = Color(0xFF1FD07A);
  static const Color accentGreenOn = Color(0xFF181A20);
  static const Color brandYellow = Color(0xFFFCD535);
}

class ShareSheetType {
  ShareSheetType._();

  static const TextStyle sheetTitle = TextStyle(
    fontSize: 18,
    height: 22 / 18,
    fontWeight: FontWeight.w700,
    color: ShareSheetColors.textPrimary,
  );

  static const TextStyle actionLabel = TextStyle(
    fontSize: 15,
    height: 18 / 15,
    fontWeight: FontWeight.w700,
    color: ShareSheetColors.accentGreen,
  );

  static const TextStyle bodyCaption = TextStyle(
    fontSize: 13,
    height: 20 / 13,
    fontWeight: FontWeight.w400,
    color: ShareSheetColors.textMuted,
  );

  static const TextStyle fieldLabel = TextStyle(
    fontSize: 12,
    height: 14 / 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.6,
    color: ShareSheetColors.textMuted,
  );

  static const TextStyle codeDisplay = TextStyle(
    fontFamily: monoFont,
    fontSize: 32,
    height: 38 / 32,
    fontWeight: FontWeight.w700,
    letterSpacing: 6,
    color: ShareSheetColors.handleFill,
  );

  static const TextStyle optionLabel = TextStyle(
    fontSize: 11,
    height: 13 / 11,
    fontWeight: FontWeight.w600,
    color: ShareSheetColors.textFaint,
  );
}
