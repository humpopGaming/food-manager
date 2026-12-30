import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_item.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/account_deletion_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/membership_service.dart';

ShoppingList _list(String id, {String? householdId, String? owner}) => ShoppingList(
      id: id,
      name: id,
      displayOrder: 0,
      categoryOrder: <String>[],
      items: <ShoppingItem>[],
      householdId: householdId,
      ownerDeviceId: owner,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

/// Records every collaborator call in order so tests can assert the sequence.
class _Harness {
  _Harness({this.lists = const <ShoppingList>[], this.offline = false, this.idTokenValue = 'id-token'});

  final List<ShoppingList> lists;
  final bool offline;
  final String? idTokenValue;
  final List<String> calls = <String>[];
  final List<(Object, String)> reported = <(Object, String)>[];

  Object? deleteHouseholdError;
  Object? leaveError;
  Object? deleteAccountError;

  AccountDeletionService build() => AccountDeletionService(
        deviceId: () async => 'this-device',
        sharedLists: () async => lists.where((ShoppingList l) => l.householdId != null).toList(),
        deleteHousehold: (String householdId, String deviceId) async {
          calls.add('deleteHousehold:$householdId:$deviceId');
          if (deleteHouseholdError != null) throw deleteHouseholdError!;
        },
        leaveHousehold: (String householdId) async {
          calls.add('leave:$householdId');
          if (leaveError != null) throw leaveError!;
        },
        detachList: (String listId) async => calls.add('detach:$listId'),
        idToken: () async => idTokenValue,
        deleteAccount: (String token) async {
          calls.add('deleteAccount:$token');
          if (deleteAccountError != null) throw deleteAccountError!;
        },
        signOutLocally: () async => calls.add('signOutLocally'),
        isOffline: () => offline,
        onError: (Object error, StackTrace? stack, String context) => reported.add((error, context)),
      );
}

void main() {
  test('no shared lists: deletes the account then signs out locally', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('a')]);

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.deleted);

    expect(h.calls, <String>['deleteAccount:id-token', 'signOutLocally']);
  });

  test('an owned shared list is deleted server-side, then kept locally as local-only', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('mine', householdId: 'h1', owner: 'this-device')]);

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.deleted);

    expect(h.calls, <String>[
      'deleteHousehold:h1:this-device',
      'detach:mine',
      'deleteAccount:id-token',
      'signOutLocally',
    ]);
  });

  test("someone else's shared list is left, then kept locally as local-only", () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('theirs', householdId: 'h2', owner: 'other-device')]);

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.deleted);

    expect(h.calls, <String>['leave:h2', 'detach:theirs', 'deleteAccount:id-token', 'signOutLocally']);
  });

  test('the server account is deleted last, after every shared list is handled', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[
      _list('mine', householdId: 'h1', owner: 'this-device'),
      _list('theirs', householdId: 'h2', owner: 'other-device'),
    ]);

    await h.build().deleteAccount();

    expect(h.calls.indexOf('deleteAccount:id-token'), greaterThan(h.calls.indexOf('detach:mine')));
    expect(h.calls.indexOf('deleteAccount:id-token'), greaterThan(h.calls.indexOf('detach:theirs')));
  });

  test('offline: fails fast without touching anything', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('mine', householdId: 'h1', owner: 'this-device')], offline: true);

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.calls, isEmpty);
    expect(h.reported, isEmpty);
  });

  test('a connectivity failure on the account call fails without signing out, and is not reported', () async {
    final _Harness h = _Harness()..deleteAccountError = const SocketException('no route');

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.calls, <String>['deleteAccount:id-token']); // no signOutLocally
    expect(h.reported, isEmpty);
  });

  test('a timeout while deleting an owned list aborts before the account call, not reported', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('mine', householdId: 'h1', owner: 'this-device')])
      ..deleteHouseholdError = TimeoutException('slow');

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.calls, <String>['deleteHousehold:h1:this-device']); // never detached, account untouched
    expect(h.reported, isEmpty);
  });

  test('leaving while offline (MembershipOfflineException) is a connectivity failure, not reported', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('theirs', householdId: 'h2', owner: 'other-device')])
      ..leaveError = MembershipOfflineException();

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.reported, isEmpty);
    expect(h.calls, isNot(contains('deleteAccount:id-token')));
  });

  test('a connection dropped mid-response (HttpException) is not reported (#149)', () async {
    final _Harness h = _Harness()..deleteAccountError = const HttpException('Connection closed while receiving data');

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.reported, isEmpty);
  });

  test('a server error is a failure and IS reported under account.delete', () async {
    final HouseholdRequestException boom = HouseholdRequestException(statusCode: 500, body: 'oops');
    final _Harness h = _Harness()..deleteAccountError = boom;

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.calls, isNot(contains('signOutLocally')));
    expect(h.reported.single.$2, 'account.delete');
    expect(h.reported.single.$1, boom);
  });

  test('a retry after a partial failure completes (every step is idempotent)', () async {
    final _Harness h = _Harness(lists: <ShoppingList>[_list('mine', householdId: 'h1', owner: 'this-device')])
      ..deleteAccountError = const SocketException('flaky');
    final AccountDeletionService service = h.build();

    expect(await service.deleteAccount(), AccountDeletionOutcome.failed);
    h.deleteAccountError = null;
    expect(await service.deleteAccount(), AccountDeletionOutcome.deleted);

    expect(h.calls.last, 'signOutLocally');
  });

  test('a missing Google token fails without deleting anything server-side', () async {
    final _Harness h = _Harness(idTokenValue: null);

    expect(await h.build().deleteAccount(), AccountDeletionOutcome.failed);

    expect(h.calls, isEmpty);
  });
}
