import 'package:flutter/material.dart';

import '../services/invite_service.dart';
import '../services/list_repository.dart' show DuplicateListMode;
import '../theme.dart';
import 'duplicate_list_sheet.dart';
import 'share_list_sheet.dart';

/// Double-tap actions sheet for one list on Lists Home (FR-015): rename (any
/// member, Acceptance Scenarios 1-2), duplicate (any member — duplication
/// never touches ownership, FR-019), and share/delete — the latter two
/// owner-only (FR-020/FR-035; a list with no owner distinction, i.e. never
/// shared, always counts as owned). Leave is added by a later story.
///
/// Delete shows a confirmation dialog (FR-018) before calling [delete] —
/// the caller (Lists Home) owns the undo-toast state afterward, mirroring
/// how item deletion's undo already works on `ShoppingListPage`.
Future<void> showListActionsSheet(
  BuildContext context, {
  required String currentName,
  required bool isOwner,
  required Future<void> Function(String name) rename,
  required Future<InviteResult> Function(String inviteeLabel) generateInvite,
  required Future<void> Function() delete,
  required Future<void> Function(DuplicateListMode mode) duplicate,
  bool isSignedIn = false,
  bool isDesignatedVoiceList = false,
  Future<void> Function()? designateVoiceList,
  Future<void> Function()? unlinkVoiceList,
}) async {
  final String? action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => ListActionsSheet(
      currentName: currentName,
      isOwner: isOwner,
      rename: rename,
      isSignedIn: isSignedIn,
      isDesignatedVoiceList: isDesignatedVoiceList,
    ),
  );
  if (!context.mounted) {
    return;
  }
  if (action == 'share') {
    await showShareListSheet(context, generateInvite: generateInvite);
  } else if (action == 'duplicate') {
    final DuplicateListMode? mode = await showDuplicateListSheet(context);
    if (mode != null) {
      await duplicate(mode);
    }
  } else if (action == 'designateVoiceList') {
    await designateVoiceList?.call();
  } else if (action == 'unlinkVoiceList') {
    await unlinkVoiceList?.call();
  } else if (action == 'delete') {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: const Text('Delete this list?', style: TextStyle(color: AppColors.textPrimary)),
        content: const Text(
          "This list and all its items will be permanently removed.",
          style: TextStyle(color: AppColors.textMuted),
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
    this.isSignedIn = false,
    this.isDesignatedVoiceList = false,
    super.key,
  });

  final String currentName;
  final bool isOwner;
  final Future<void> Function(String name) rename;
  final bool isSignedIn;
  final bool isDesignatedVoiceList;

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
              onPressed: () => Navigator.of(context).pop('duplicate'),
              child: const Text('Duplicate list'),
            ),
            if (widget.isOwner) ...<Widget>[
              TextButton(
                onPressed: () => Navigator.of(context).pop('share'),
                child: const Text('Share list'),
              ),
              if (widget.isSignedIn)
                TextButton(
                  onPressed: () => Navigator.of(context).pop(
                    widget.isDesignatedVoiceList ? 'unlinkVoiceList' : 'designateVoiceList',
                  ),
                  child: Text(widget.isDesignatedVoiceList ? 'Unlink Alexa voice list' : 'Set as Alexa voice list'),
                ),
              TextButton(
                onPressed: () => Navigator.of(context).pop('delete'),
                child: const Text('Delete list', style: TextStyle(color: AppColors.danger)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
