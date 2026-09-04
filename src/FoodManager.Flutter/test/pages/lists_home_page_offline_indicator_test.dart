import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/services/google_sign_in_service.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  GoogleAccount? _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current;
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

class _Probe implements ConnectivityProbe {
  _Probe(this.online);
  bool online;
  final StreamController<bool> controller = StreamController<bool>.broadcast();
  @override
  Future<bool> isOnline() async => online;
  @override
  Stream<bool> onChange() => controller.stream;
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('the offline glyph shows next to the title while offline and clears when connectivity returns',
      (tester) async {
    final _Probe probe = _Probe(false);
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      connectivityService: ConnectivityService(probe: probe),
    );

    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    expect(find.byIcon(Icons.cloud_off), findsOneWidget);
    expect(find.bySemanticsLabel('No network connection'), findsWidgets);

    probe.controller.add(true);
    await tester.pump();

    expect(find.byIcon(Icons.cloud_off), findsNothing);

    await probe.controller.close();
  });
}
