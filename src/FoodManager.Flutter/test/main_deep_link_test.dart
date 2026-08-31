import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/main.dart';
import 'package:food_manager/services/alexa_connection_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/deep_link_service.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/session_token_store.dart';
import 'package:food_manager/services/settings_service.dart';

import 'test_support.dart';

class _FakeDeepLinks extends DeepLinkService {
  _FakeDeepLinks() : super.forTest();
  final StreamController<Uri> controller = StreamController<Uri>.broadcast();
  Uri? initial;
  @override
  Stream<Uri> get uriLinkStream => controller.stream;
  @override
  Future<Uri?> getInitialLink() async => initial;
}

class _SpyConnection extends AlexaConnectionService {
  _SpyConnection()
      : super(
          householdRepository: HouseholdRepository(),
          sessionTokenStore: SessionTokenStore(),
          analytics: AnalyticsService(settingsService: SettingsService()),
        );
  final List<Uri> handled = <Uri>[];
  int refreshCalls = 0;

  /// Whether the fake claims to have taken ownership of resolving status (see
  /// [AlexaConnectionService.handleIncomingLink]).
  bool tookOwnership = true;

  @override
  Future<bool> handleIncomingLink(Uri uri) async {
    handled.add(uri);
    return tookOwnership;
  }
  @override
  Future<void> refresh() async => refreshCalls++;
  @override
  Future<bool> onAppResumed() async => false;
}

void main() {
  setUp(createTempDocumentsDir);

  testWidgets('an incoming /alexa/linked App Link drives handleIncomingLink', (tester) async {
    final deepLinks = _FakeDeepLinks();
    final spy = _SpyConnection();
    final services = AppServices(
      deepLinkService: deepLinks,
      alexaConnectionService: spy,
    );

    await pumpWithRealIO(tester, FoodManagerApp(services: services));

    final uri = Uri.parse('https://api.example.com/alexa/linked?code=abc&state=nonce-1');
    deepLinks.controller.add(uri);
    await tester.pump();

    expect(spy.handled, <Uri>[uri]);

    // An unrelated deep link is ignored.
    deepLinks.controller.add(Uri.parse('https://api.example.com/something-else'));
    await tester.pump();
    expect(spy.handled.length, 1);
  });

  testWidgets('an initial (cold-start) /alexa/linked link drives handleIncomingLink', (tester) async {
    final deepLinks = _FakeDeepLinks()
      ..initial = Uri.parse('https://api.example.com/alexa/linked?code=abc&state=n2');
    final spy = _SpyConnection();
    final services = AppServices(deepLinkService: deepLinks, alexaConnectionService: spy);

    await pumpWithRealIO(tester, FoodManagerApp(services: services));

    expect(spy.handled.single.queryParameters['state'], 'n2');
  });

  testWidgets('cold-start /alexa/linked link suppresses the standalone refresh (Workstream C)', (tester) async {
    final deepLinks = _FakeDeepLinks()
      ..initial = Uri.parse('https://api.example.com/alexa/linked?code=abc&state=n3');
    final spy = _SpyConnection();
    final services = AppServices(deepLinkService: deepLinks, alexaConnectionService: spy);

    await pumpWithRealIO(tester, FoodManagerApp(services: services));
    await tester.pump();

    expect(spy.handled, hasLength(1));
    expect(spy.refreshCalls, 0);
  });

  // Round-5 blocker: the old code returned "handled" on a bare path match, so a cold start from a
  // stale or unusable /alexa/linked link (missing code/state, a foreign nonce, a corrupt stored
  // attempt) suppressed the authoritative refresh — leaving an already-linked user stuck on
  // "not connected · couldn't refresh" for the entire session. The signal is now "did I actually
  // resolve status", not "did the URI match".
  testWidgets('cold-start /alexa/linked that resolved nothing still refreshes status', (tester) async {
    final deepLinks = _FakeDeepLinks()
      ..initial = Uri.parse('https://api.example.com/alexa/linked?code=abc&state=stale');
    final spy = _SpyConnection()..tookOwnership = false;
    final services = AppServices(deepLinkService: deepLinks, alexaConnectionService: spy);

    await pumpWithRealIO(tester, FoodManagerApp(services: services));
    await tester.pump();

    expect(spy.handled, hasLength(1));
    expect(spy.refreshCalls, 1);
  });

  testWidgets('cold-start with no deep link still refreshes status once', (tester) async {
    final deepLinks = _FakeDeepLinks();
    final spy = _SpyConnection();
    final services = AppServices(deepLinkService: deepLinks, alexaConnectionService: spy);

    await pumpWithRealIO(tester, FoodManagerApp(services: services));
    await tester.pump();

    expect(spy.refreshCalls, 1);
  });
}
