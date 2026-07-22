import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/invite_service.dart';
import '../theme.dart';

/// Bottom sheet shown from "Join via code" — enters a 5-digit invite code,
/// confirms the destructive replace-local-list step (research.md §6) before
/// redeeming, and shows a distinct message per failure reason (Acceptance
/// Scenario 2.4).
Future<void> showJoinHouseholdSheet(
  BuildContext context, {
  required Future<RedeemResult> Function(String code) redeemInvite,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => JoinHouseholdSheet(redeemInvite: redeemInvite),
  );
}

class JoinHouseholdSheet extends StatefulWidget {
  const JoinHouseholdSheet({required this.redeemInvite, super.key});

  final Future<RedeemResult> Function(String code) redeemInvite;

  @override
  State<JoinHouseholdSheet> createState() => _JoinHouseholdSheetState();
}

class _JoinHouseholdSheetState extends State<JoinHouseholdSheet> {
  final TextEditingController _codeCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  bool _joined = false;

  Future<void> _join() async {
    final String code = _codeCtrl.text.trim();
    if (code.isEmpty) return;

    final bool confirmed = await _confirmReplace() ?? false;
    if (!confirmed || !mounted) return;

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.redeemInvite(code);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _joined = true;
      });
    } on RedeemException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _messageFor(e.reason);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not join. Check your connection and try again.';
      });
    }
  }

  String _messageFor(RedeemFailureReason reason) {
    switch (reason) {
      case RedeemFailureReason.alreadyRedeemed:
        return 'That code has already been used.';
      case RedeemFailureReason.expired:
        return 'That code has expired.';
      case RedeemFailureReason.notFound:
        return "We couldn't find that code. Check it and try again.";
    }
  }

  Future<bool?> _confirmReplace() {
    return showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: const Text('Replace this device\'s list?', style: TextStyle(color: AppColors.textPrimary)),
        content: const Text(
          "Joining will replace this device's current shopping list with the shared list. This can't be undone.",
          style: TextStyle(color: AppColors.textMuted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Replace my list', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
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
              'Join via code',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 16),
            if (_joined)
              const Text(
                "You've joined the shared list.",
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.primary, fontSize: 14, fontWeight: FontWeight.w600),
              )
            else ...[
              TextField(
                controller: _codeCtrl,
                enabled: !_loading,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: monoFont,
                  fontSize: 28,
                  letterSpacing: 6,
                  color: AppColors.textPrimary,
                ),
                decoration: const InputDecoration(hintText: '00000'),
              ),
              const SizedBox(height: 16),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.danger, fontSize: 13),
                  ),
                ),
              ElevatedButton(
                onPressed: _loading ? null : _join,
                child: _loading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.onAccentText),
                      )
                    : const Text('Join'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
