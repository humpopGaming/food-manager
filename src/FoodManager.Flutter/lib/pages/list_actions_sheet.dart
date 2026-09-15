import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:share_plus/share_plus.dart';

import '../design/design.dart' show FmCollaboratorPerson, FmShareInviteResult, showFmShareListSheet;
import '../services/alexa_connection_service.dart' show DrawerAlexaState;
import '../services/invite_service.dart';
import '../services/list_repository.dart' show DuplicateListMode;
import '../theme.dart';
import 'duplicate_list_sheet.dart';

/// Double-tap actions sheet for one list on Lists Home (FR-015): rename (any
/// member), duplicate (any member), share/delete (owner-only), and the Alexa
/// four-state matrix (spec 012, FR-024) — "Connect to Alexa" / "using this
/// list" / "Alexa is using \"B\"" / "no list chosen yet".
///
/// The Alexa state is derived by the caller from the single
/// `AlexaConnectionService` notifier (spec 012, research.md §7) — this sheet
/// never fetches. When [offline] and not yet connected, a muted "No network
/// connection" caption sits under "Connect to Alexa"; every non-Alexa action
/// stays enabled regardless.
Future<void> showListActionsSheet(
  BuildContext context, {
  required String currentName,
  required bool isOwner,
  required Future<void> Function(String name) rename,
  required Future<InviteResult> Function(String inviteeLabel) generateInvite,
  required String viewerDeviceId,
  required Future<List<FmCollaboratorPerson>> Function() loadCollaborators,
  required Future<void> Function() delete,
  required Future<void> Function(DuplicateListMode mode) duplicate,
  DrawerAlexaState alexaState = DrawerAlexaState.notConnected,
  String? alexaEmail,
  String? otherListName,
  bool offline = false,
  Future<void> Function()? connectToAlexa,
  Future<void> Function()? useThisListForAlexa,
  Future<void> Function()? stopUsingThisListForAlexa,
}) async {
  final String? action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => ListActionsSheet(
      currentName: currentName,
      isOwner: isOwner,
      rename: rename,
      alexaState: alexaState,
      alexaEmail: alexaEmail,
      otherListName: otherListName,
      offline: offline,
    ),
  );
  if (!context.mounted) {
    return;
  }
  if (action == 'share') {
    await showFmShareListSheet(
      context,
      listName: currentName,
      viewerDeviceId: viewerDeviceId,
      generateInvite: (String recipientName) async {
        final InviteResult result = await generateInvite(recipientName);
        return FmShareInviteResult(code: result.inviteCode, expiresAt: result.expiresAt);
      },
      loadCollaborators: loadCollaborators,
      onShareText: (String code) => unawaited(SharePlus.instance.share(
        ShareParams(text: 'Join my Food Manager list — use code $code to join.'),
      )),
      onShareWhatsApp: (String code) => unawaited(SharePlus.instance.share(
        ShareParams(text: 'Join my Food Manager list — use code $code to join.'),
      )),
      onCopyCode: (String code) => unawaited(Clipboard.setData(ClipboardData(text: code))),
    );
  } else if (action == 'duplicate') {
    final DuplicateListMode? mode = await showDuplicateListSheet(context);
    if (mode != null) {
      await duplicate(mode);
    }
  } else if (action == 'connectToAlexa') {
    await connectToAlexa?.call();
  } else if (action == 'useThisListForAlexa') {
    await useThisListForAlexa?.call();
  } else if (action == 'stopUsingThisListForAlexa') {
    await stopUsingThisListForAlexa?.call();
  } else if (action == 'delete') {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: const Text('Delete this list?', style: TextStyle(color: AppColors.textPrimary)),
        content: const Text(
          "This list and all its items will be permanently removed.",
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await delete();
    }
  }
}

class ListActionsSheet extends StatefulWidget {
  const ListActionsSheet({
    required this.currentName,
    required this.isOwner,
    required this.rename,
    this.alexaState = DrawerAlexaState.notConnected,
    this.alexaEmail,
    this.otherListName,
    this.offline = false,
    super.key,
  });

  final String currentName;
  final bool isOwner;
  final Future<void> Function(String name) rename;
  final DrawerAlexaState alexaState;
  final String? alexaEmail;
  final String? otherListName;
  final bool offline;

  @override
  State<ListActionsSheet> createState() => _ListActionsSheetState();
}

class _ListActionsSheetState extends State<ListActionsSheet> {
  late final TextEditingController _nameController = TextEditingController(text: widget.currentName);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _commitRename() async {
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await widget.rename(_nameController.text);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop();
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

  void _pop(String action) => Navigator.of(context).pop(action);

  /// The Alexa four-state matrix row (FR-024). An `email` prefix is shown wherever the identity is
  /// held (FR-005). Re-point / stop actions are owner-only (spec 007 ownership rule holds).
  List<Widget> _alexaRows() {
    final String? email = widget.alexaEmail;
    final rows = <Widget>[];

    switch (widget.alexaState) {
      case DrawerAlexaState.notConnected:
        rows.add(TextButton(
          onPressed: () => _pop('connectToAlexa'),
          child: const Text('Connect to Alexa'),
        ));
        if (widget.offline) {
          rows.add(_alexaCaption('No network connection'));
        }
      case DrawerAlexaState.thisList:
        rows.add(_alexaCaption(
          email == null ? 'Alexa connected — using this list' : 'Alexa connected · $email — using this list',
        ));
        if (widget.isOwner) {
          rows.add(TextButton(
            onPressed: () => _pop('stopUsingThisListForAlexa'),
            child: const Text('Stop using this list for Alexa'),
          ));
        }
      case DrawerAlexaState.otherList:
        rows.add(_alexaCaption('Alexa is using "${widget.otherListName ?? 'another list'}"'));
        if (widget.isOwner) {
          rows.add(TextButton(
            onPressed: () => _pop('useThisListForAlexa'),
            child: const Text('Use this list instead'),
          ));
        }
      case DrawerAlexaState.noListChosen:
        rows.add(_alexaCaption('Alexa connected · no list chosen yet'));
        if (widget.isOwner) {
          rows.add(TextButton(
            onPressed: () => _pop('useThisListForAlexa'),
            child: const Text('Use this list for Alexa'),
          ));
        }
    }

    return rows;
  }

  Widget _alexaCaption(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        child: Text(text, style: const TextStyle(color: AppColors.textSecondary, fontSize: 13)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          border: const Border(top: BorderSide(color: AppColors.borderStrong)),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), offset: const Offset(0, -18), blurRadius: 40)],
        ),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              margin: const EdgeInsets.only(top: 10),
              alignment: Alignment.center,
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(color: AppColors.gray300, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _saving ? null : _commitRename,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.only(top: 4, bottom: 14),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: Colors.transparent,
                ),
                child: const Text(
                  'Done',
                  style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
            ),
            Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.borderStrong),
                color: AppColors.appBackground,
                borderRadius: BorderRadius.circular(6),
              ),
              child: TextField(
                controller: _nameController,
                enabled: !_saving,
                autofocus: true,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                decoration: const InputDecoration(
                  isDense: true,
                  isCollapsed: true,
                  border: InputBorder.none,
                  hintText: 'List name',
                  hintStyle: TextStyle(color: AppColors.textFaint),
                ),
                onSubmitted: (_) => _commitRename(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: const TextStyle(color: AppColors.danger, fontSize: 13)),
              ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => _pop('duplicate'),
              child: const Text('Duplicate list'),
            ),
            if (widget.isOwner)
              TextButton(
                onPressed: () => _pop('share'),
                child: const Text('Share list'),
              ),
            ..._alexaRows(),
            if (widget.isOwner)
              TextButton(
                onPressed: () => _pop('delete'),
                child: const Text('Delete list', style: TextStyle(color: AppColors.danger)),
              ),
          ],
        ),
      ),
    );
  }
}
