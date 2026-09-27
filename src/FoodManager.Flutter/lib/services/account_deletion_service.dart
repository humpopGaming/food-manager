import 'dart:async';
import 'dart:io';

import '../models/shopping_list.dart';
import 'error_reporting_service.dart';
import 'membership_service.dart';

enum AccountDeletionOutcome {
  /// The server account is gone and this device is signed out.
  deleted,

  /// Nothing was signed out locally; the user can retry (every step is idempotent).
  failed,
}

/// In-app account deletion (spec 020, US3 — Play's User Data policy). Orchestrates, in order:
///
/// 1. For every local list that is shared: delete it server-side when this device owns it,
///    otherwise leave it — then detach it locally so the user **keeps their own copy** as a
///    local-only list (constitution: local-first, never destroy the user's lists).
/// 2. `DELETE /users/me` — the Alexa link, session tokens and account record.
/// 3. Sign out locally.
///
/// The server account goes last so a failure anywhere earlier leaves it intact and retryable. All
/// collaborators are narrow function seams (wired to the real services in `AppServices`) so the
/// sequencing is unit-testable without HTTP.
class AccountDeletionService {
  AccountDeletionService({
    required Future<String> Function() deviceId,
    required Future<List<ShoppingList>> Function() sharedLists,
    required Future<void> Function(String householdId, String deviceId) deleteHousehold,
    required Future<void> Function(String householdId) leaveHousehold,
    required Future<void> Function(String listId) detachList,
    required Future<String?> Function() idToken,
    required Future<void> Function(String idToken) deleteAccount,
    required Future<void> Function() signOutLocally,
    required bool Function() isOffline,
    ErrorReporter? onError,
  })  : _deviceId = deviceId,
        _sharedLists = sharedLists,
        _deleteHousehold = deleteHousehold,
        _leaveHousehold = leaveHousehold,
        _detachList = detachList,
        _idToken = idToken,
        _deleteAccount = deleteAccount,
        _signOutLocally = signOutLocally,
        _isOffline = isOffline,
        _onError = onError;

  final Future<String> Function() _deviceId;
  final Future<List<ShoppingList>> Function() _sharedLists;
  final Future<void> Function(String householdId, String deviceId) _deleteHousehold;
  final Future<void> Function(String householdId) _leaveHousehold;
  final Future<void> Function(String listId) _detachList;
  final Future<String?> Function() _idToken;
  final Future<void> Function(String idToken) _deleteAccount;
  final Future<void> Function() _signOutLocally;
  final bool Function() _isOffline;
  final ErrorReporter? _onError;

  Future<AccountDeletionOutcome> deleteAccount() async {
    // Fail fast rather than start a multi-call sequence that a dead connection would leave
    // half-done (and a request that would just hang until its timeout).
    if (_isOffline()) return AccountDeletionOutcome.failed;

    try {
      // Resolve the credential up front: better to fail now than after detaching lists.
      final String? token = await _idToken();
      if (token == null || token.isEmpty) return AccountDeletionOutcome.failed;

      final String deviceId = await _deviceId();
      for (final ShoppingList list in await _sharedLists()) {
        final String householdId = list.householdId!;
        if (list.isOwnedByDevice(deviceId)) {
          await _deleteHousehold(householdId, deviceId);
        } else {
          await _leaveHousehold(householdId);
        }
        await _detachList(list.id);
      }

      await _deleteAccount(token);
      await _signOutLocally();
      return AccountDeletionOutcome.deleted;
    } catch (error, stack) {
      // Connectivity failures are expected on a phone and deliberately never reported
      // (CLAUDE.md, Error reporting); anything else is a real fault worth capturing.
      if (!_isConnectivity(error)) _onError?.call(error, stack, 'account.delete');
      return AccountDeletionOutcome.failed;
    }
  }

  static bool _isConnectivity(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is MembershipOfflineException;
}
