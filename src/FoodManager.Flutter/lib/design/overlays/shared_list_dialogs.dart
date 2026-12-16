// The two confirmations for ending access to a shared list, shared by every place that offers
// them so the wording stays the same.
library;

import 'package:flutter/material.dart';

import 'destructive_confirm_dialog.dart';

/// True once the user confirms leaving a list someone else shared.
Future<bool> showFmLeaveListDialog(BuildContext context, {String? listName}) async =>
    await showFmDestructiveConfirmDialog(
      context,
      icon: Icons.logout,
      confirmIcon: Icons.logout,
      title: listName == null ? 'Leave this list?' : 'Leave "$listName"?',
      message: 'It will be removed from this phone. Others keep it. You need a new code to join again.',
      confirmLabel: 'Yes, Leave List',
      cancelLabel: 'Stay On List',
    ) ??
    false;

/// True once the owner confirms removing [name] from their list.
Future<bool> showFmRemovePersonDialog(BuildContext context, {required String name}) async =>
    await showFmDestructiveConfirmDialog(
      context,
      icon: Icons.person_remove,
      confirmIcon: Icons.person_remove,
      title: 'Remove $name?',
      message: '$name loses this list. You keep it and all its items.',
      confirmLabel: 'Yes, Remove $name',
    ) ??
    false;
