import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/shared_list_actions.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/membership_service.dart';

import '../test_support.dart';

class _DroppedMembership extends MembershipService {
  _DroppedMembership()
      : super(householdRepository: HouseholdRepository(), connectivityService: ConnectivityService());

  @override
  Future<void> removeMember(String householdId, String memberId) async =>
      throw const HttpException('Connection closed while receiving data');
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('removing a member over a dropped connection shows the offline message (#149)', (tester) async {
    final AppServices services = AppServices(membershipService: _DroppedMembership());
    bool? removed;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => TextButton(
            onPressed: () async => removed = await removeListMember(context, services, 'household-1', 'member-2'),
            child: const Text('remove'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('remove'));
    await tester.pump();

    expect(removed, isFalse);
    expect(find.text("No network connection — try again once you're back online."), findsOneWidget);
  });
}
