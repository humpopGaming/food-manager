import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../services/app_services.dart';
import '../services/membership_service.dart';

const String _offline = "No network connection — try again once you're back online.";

/// Leaves a shared list. False, with a message and the list kept, if it could not be done.
Future<bool> leaveSharedList(BuildContext context, AppServices services, String householdId, String listName) async {
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  final bool left = await _attempt(
    context,
    services,
    () => services.leaveSharedList(householdId),
    area: 'membership.leave',
    failure: "Couldn't leave the list. Please try again.",
  );
  if (left) messenger?.showSnackBar(SnackBar(content: Text('You left "$listName".')));
  return left;
}

/// Removes a member from the owner's list. False, with a message, if it could not be done.
Future<bool> removeListMember(BuildContext context, AppServices services, String householdId, String deviceId) =>
    _attempt(
      context,
      services,
      () => services.membershipService.removeMember(householdId, deviceId),
      area: 'membership.remove',
      failure: "Couldn't remove them. Please try again.",
    );

Future<bool> _attempt(
  BuildContext context,
  AppServices services,
  Future<void> Function() action, {
  required String area,
  required String failure,
}) async {
  // Taken before the await: the sheet or page asking may be gone by the time it fails.
  final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await action();
    return true;
  } catch (error, stack) {
    final bool offline = error is MembershipOfflineException || error is SocketException || error is TimeoutException;
    if (!offline) services.errorReportingService.report(error, stack, area);
    messenger?.showSnackBar(SnackBar(content: Text(offline ? _offline : failure)));
    return false;
  }
}
