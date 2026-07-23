import 'package:flutter/material.dart';

import '../services/invite_service.dart';
import '../theme.dart';

/// Bottom sheet shown from "Share list" — first collects a required
/// owner-assigned name for whoever will redeem the code (FR-029), then
/// generates a single-use invite (FR-001) and displays its 5-digit code (no
/// deep-link/URL, Clarifications Q3), mirroring `EditItemSheet`'s sheet
/// pattern.
Future<void> showShareListSheet(
  BuildContext context, {
  required Future<InviteResult> Function(String inviteeLabel) generateInvite,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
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

class _ShareListSheetState extends State<ShareListSheet> {
  final TextEditingController _labelController = TextEditingController();
  InviteResult? _result;
  bool _loading = false;
  bool _failed = false;

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final String label = _labelController.text.trim();
    if (label.isEmpty) {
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          border: const Border(top: BorderSide(color: AppColors.borderStrong)),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 20),
              alignment: Alignment.center,
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppColors.gray300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const Text(
              'Share list',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            if (_loading)
              const Center(child: CircularProgressIndicator(color: AppColors.primary))
            else if (_failed)
              Column(
                children: [
                  const Text(
                    'Could not generate an invite. Check your connection and try again.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.danger, fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  TextButton(onPressed: _generate, child: const Text('Try again')),
                ],
              )
            else if (_result != null)
              Column(
                children: [
                  Text(
                    _result!.inviteCode,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: monoFont,
                      fontSize: 40,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                      letterSpacing: 6,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Enter this code on another device to share this list.\nExpires in 1 hour.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                ],
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Generate code for:',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('inviteeLabelField'),
                    controller: _labelController,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _generate(),
                    textInputAction: TextInputAction.done,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: "e.g. Alex's phone",
                      hintStyle: TextStyle(color: AppColors.textFaint),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _labelController.text.trim().isEmpty ? null : _generate,
                    child: const Text('Generate'),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
