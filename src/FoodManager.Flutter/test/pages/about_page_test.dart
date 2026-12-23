import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/design.dart';
import 'package:food_manager/models/google_account.dart';
import 'package:food_manager/pages/about_page.dart';
import 'package:food_manager/services/account_deletion_service.dart';
import 'package:food_manager/services/ads_service.dart';
import 'package:food_manager/services/analytics_service.dart';
import 'package:food_manager/services/api_config.dart';
import 'package:food_manager/services/app_services.dart';
import 'package:food_manager/services/feedback_service.dart' show LaunchUri;
import 'package:food_manager/services/google_sign_in_service.dart';
import 'package:food_manager/services/settings_service.dart';

import 'package:path_provider/path_provider.dart';

import '../test_support.dart';

class _FakeGoogleAuthClient implements GoogleAuthClient {
  _FakeGoogleAuthClient({GoogleAccount? initialAccount}) : _current = initialAccount;
  GoogleAccount? _current;
  @override
  GoogleAccount? get currentAccount => _current;
  @override
  Future<GoogleAccount?> signIn() async => _current = const GoogleAccount(email: 'alice@example.com', name: 'Alice');
  @override
  Future<void> signOut() async => _current = null;
  @override
  Future<String?> idToken() async => 'fake-id-token';
  @override
  Future<GoogleAccount?> restoreSession() async => _current;
}

class _RecordingSink implements AnalyticsSink {
  bool? collectionEnabled;
  @override
  Future<void> logEvent(String name, Map<String, Object?> parameters) async {}
  @override
  Future<void> setCollectionEnabled(bool enabled) async => collectionEnabled = enabled;
}

/// A deletion service whose server call either succeeds or throws a non-connectivity error.
AccountDeletionService _deletion({required bool succeeds, Completer<void>? gate, List<String>? calls}) =>
    AccountDeletionService(
      deviceId: () async => 'this-device',
      sharedLists: () async => const [],
      deleteHousehold: (String h, String d) async {},
      leaveHousehold: (String h) async {},
      detachList: (String id) async {},
      idToken: () async => 'id-token',
      deleteAccount: (String token) async {
        calls?.add('deleteAccount');
        if (gate != null) await gate.future;
        if (!succeeds) throw StateError('server said no');
      },
      signOutLocally: () async => calls?.add('signOutLocally'),
      isOffline: () => false,
    );

class _CountingAds implements AdsPlatform {
  int optionsShown = 0;
  @override
  Future<AdsConsentResult> gatherConsentAndStart() async =>
      const AdsConsentResult(canRequestAds: false, privacyOptionsRequired: true);
  @override
  Future<void> showPrivacyOptions() async => optionsShown++;
}

void main() {
  setUp(createTempDocumentsDir);

  AppServices makeServices({GoogleAccount? account, SettingsService? settings, _RecordingSink? sink}) => AppServices(
        googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient(initialAccount: account)),
        analyticsService:
            AnalyticsService(settingsService: settings ?? SettingsService(), sink: sink ?? _RecordingSink(), enabled: true),
      );

  const GoogleAccount alice = GoogleAccount(email: 'alice@example.com', name: 'Alice');

  Future<void> pumpAbout(
    WidgetTester tester,
    AppServices services, {
    LaunchUri? launch,
    AccountDeletionService? deletion,
    void Function(Object? result)? onResult,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final Object? result = await Navigator.of(context).push<Object?>(MaterialPageRoute<Object?>(
                  builder: (_) => AboutPage(
                    services: services,
                    version: '0.1.013',
                    buildNumber: '8',
                    launch: launch,
                    accountDeletionService: deletion,
                  ),
                ));
                onResult?.call(result);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the version, privacy policy, the analytics toggle and licences', (tester) async {
    await pumpAbout(tester, makeServices());

    expect(find.text('About Food Manager'), findsOneWidget);
    expect(find.textContaining('Version 0.1.013 (Build 8)'), findsOneWidget);
    expect(find.byKey(const Key('about-privacy-policy')), findsOneWidget);
    expect(find.text('Share anonymous usage data'), findsOneWidget);
    expect(find.byKey(const Key('about-licenses')), findsOneWidget);
  });

  testWidgets('Ad privacy choices appears only where consent choices are required, and reopens them', (tester) async {
    final _CountingAds platform = _CountingAds();
    final AdsService ads = AdsService(platform: platform);
    final AppServices services = AppServices(
      googleSignInService: GoogleSignInService(client: _FakeGoogleAuthClient()),
      analyticsService: AnalyticsService(settingsService: SettingsService(), sink: _RecordingSink(), enabled: true),
      adsService: ads,
    );
    await pumpAbout(tester, services);
    expect(find.byKey(const Key('about-ad-privacy')), findsNothing);

    await ads.ensureStarted(); // the platform reports UK/EU
    await tester.pump();
    expect(find.byKey(const Key('about-ad-privacy')), findsOneWidget);
    await tester.tap(find.byKey(const Key('about-ad-privacy')));
    await tester.pump();
    expect(platform.optionsShown, 1);
  });

  testWidgets('signed out: there is no Delete account entry', (tester) async {
    await pumpAbout(tester, makeServices());

    expect(find.byKey(const Key('about-delete-account')), findsNothing);
  });

  testWidgets('signed in: Delete account is offered', (tester) async {
    await pumpAbout(tester, makeServices(account: alice));
    await tester.scrollUntilVisible(find.byKey(const Key('about-delete-account')), 200.0,
        scrollable: find.byType(Scrollable).first);

    expect(find.byKey(const Key('about-delete-account')), findsOneWidget);
  });

  testWidgets('Privacy policy opens <API_BASE_URL>/privacy-policy.html, never a hard-coded host', (tester) async {
    Uri? opened;
    await pumpAbout(tester, makeServices(), launch: (Uri uri) async {
      opened = uri;
      return true;
    });

    await tester.tap(find.byKey(const Key('about-privacy-policy')));
    await tester.pumpAndSettle();

    expect(opened.toString(), '$apiBaseUrl/privacy-policy.html');
  });

  testWidgets('a privacy policy link that cannot open shows a message instead of failing silently', (tester) async {
    await pumpAbout(tester, makeServices(), launch: (Uri uri) async => false);

    await tester.tap(find.byKey(const Key('about-privacy-policy')));
    await tester.pumpAndSettle();

    expect(find.textContaining("Couldn't open the privacy policy"), findsOneWidget);
  });

  testWidgets('"Share anonymous usage data" defaults on; turning it off persists (moved from Settings)',
      (tester) async {
    final _RecordingSink sink = _RecordingSink();
    final SettingsService settings = SettingsService();
    final AppServices services = makeServices(settings: settings, sink: sink);
    await pumpAbout(tester, services);

    final Switch toggle = tester.widget(find.byType(Switch).first);
    expect(toggle.value, isTrue);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();

    expect(sink.collectionEnabled, isFalse);
    expect(services.analyticsService.enabled, isFalse);
    expect(await settings.getAnalyticsEnabled(), isFalse);
  });

  testWidgets('A3: tapping the label (not just the switch) toggles it', (tester) async {
    final SettingsService settings = SettingsService();
    await pumpAbout(tester, makeServices(settings: settings));

    // Tap the row on the label, well away from the trailing Switch — the label must be part of
    // the target (A3).
    await tester.tapAt(tester.getCenter(find.text('Share anonymous usage data')));
    await tester.pumpAndSettle();

    expect(await settings.getAnalyticsEnabled(), isFalse);
  });

  Future<void> tapDelete(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.byKey(const Key('about-delete-account')), 200.0,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byKey(const Key('about-delete-account')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('about-delete-account')));
    await tester.pumpAndSettle();
  }

  testWidgets('Delete account asks for confirmation and says exactly what happens', (tester) async {
    await pumpAbout(tester, makeServices(account: alice), deletion: _deletion(succeeds: true));

    await tapDelete(tester);

    expect(find.text('Delete your account?'), findsOneWidget);
    expect(find.textContaining('Alexa'), findsWidgets);
    expect(find.textContaining('keep'), findsWidgets); // your lists stay on this phone
    expect(find.byKey(const Key('about-delete-confirm')), findsOneWidget);
  });

  testWidgets('Cancel leaves everything untouched', (tester) async {
    final List<String> calls = <String>[];
    await pumpAbout(tester, makeServices(account: alice), deletion: _deletion(succeeds: true, calls: calls));

    await tapDelete(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(calls, isEmpty);
    expect(find.text('About Food Manager'), findsOneWidget);
  });

  testWidgets('confirming deletes, then closes the page reporting success', (tester) async {
    Object? result;
    final List<String> calls = <String>[];
    await pumpAbout(
      tester,
      makeServices(account: alice),
      deletion: _deletion(succeeds: true, calls: calls),
      onResult: (Object? r) => result = r,
    );

    await tapDelete(tester);
    await tester.tap(find.byKey(const Key('about-delete-confirm')));
    await tester.pumpAndSettle();

    expect(calls, <String>['deleteAccount', 'signOutLocally']);
    expect(result, isTrue);
    expect(find.text('About Food Manager'), findsNothing);
  });

  testWidgets('a failure stays on the page with a retry-friendly message and no sign-out', (tester) async {
    final List<String> calls = <String>[];
    await pumpAbout(tester, makeServices(account: alice), deletion: _deletion(succeeds: false, calls: calls));

    await tapDelete(tester);
    await tester.tap(find.byKey(const Key('about-delete-confirm')));
    await tester.pumpAndSettle();

    expect(find.textContaining("Couldn't delete your account"), findsOneWidget);
    expect(find.text('About Food Manager'), findsOneWidget);
    expect(calls, isNot(contains('signOutLocally')));
    // Still offered, so the user can retry.
    expect(find.byKey(const Key('about-delete-account')), findsOneWidget);
  });

  testWidgets('while deleting, progress is shown and the button cannot be tapped twice', (tester) async {
    final Completer<void> gate = Completer<void>();
    final List<String> calls = <String>[];
    await pumpAbout(tester, makeServices(account: alice), deletion: _deletion(succeeds: true, gate: gate, calls: calls));

    await tapDelete(tester);
    await tester.tap(find.byKey(const Key('about-delete-confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byKey(const Key('about-delete-account')), warnIfMissed: false);
    await tester.pump();
    expect(calls.where((String c) => c == 'deleteAccount').length, 1);

    gate.complete();
    await tester.pumpAndSettle();
  });

  // Spec 033: "Help improve categorisation", directly under the analytics toggle.
  group('sharing Item names', () {
    const Key shareKey = Key('about-share-names');

    testWidgets('is off by default, sits under the analytics toggle and says what is sent', (tester) async {
      await pumpAbout(tester, makeServices());

      final SwitchListTile tile = tester.widget(find.byKey(shareKey));
      expect(tile.value, isFalse);
      expect(find.text('Help improve categorisation'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(shareKey)).dy,
        greaterThan(tester.getTopLeft(find.text('Share anonymous usage data')).dy),
      );
      // Whole, so no edit can drop a line spec.md records as decided (Gate 2, item 2).
      expect(
        (tile.subtitle! as Text).data,
        'Sends us the exact names of items that were sorted wrongly or not sorted, to improve sorting. '
        'This includes items added earlier or by voice, and names that others on a shared list typed or said. '
        'Names are sent as written, so leave this off if your list has personal details. '
        'Nothing identifies you. Kept for 90 days.',
      );
      final SemanticsHandle handle = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('Help improve categorisation')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('a tap on the row turns it on and off, leaving analytics alone', (tester) async {
      final SettingsService settings = SettingsService();
      final AppServices services = makeServices(settings: settings);
      await pumpAbout(tester, services);

      await tester.tap(find.text('Help improve categorisation'));
      await tester.pumpAndSettle();
      expect(await settings.getShareCategorisationNames(), isTrue);
      expect(await settings.getAnalyticsEnabled(), isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(shareKey)).value, isTrue);

      await tester.tap(find.text('Help improve categorisation'));
      await tester.pump();
      expect(await settings.getShareCategorisationNames(), isFalse);
      expect(tester.widget<SwitchListTile>(find.byKey(shareKey)).value, isFalse);
    });

    testWidgets('both toggle explanations use the higher-contrast text colour', (tester) async {
      await pumpAbout(tester, makeServices());

      final Color expected = FmColorScheme.resolve(Brightness.light).onSurfaceVariant;
      for (final SwitchListTile tile in tester.widgetList<SwitchListTile>(find.byType(SwitchListTile))) {
        expect((tile.subtitle! as Text).style!.color, expected);
      }
    });

    testWidgets('the whole explanation stays readable at 200% text', (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpAbout(tester, makeServices());

      await tester.scrollUntilVisible(find.byKey(const Key('about-licenses')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
      final SwitchListTile tile = tester.widget(find.byKey(shareKey));
      expect((tile.subtitle! as Text).maxLines, isNull);
    });

    testWidgets('a purge that fails after "off" was saved leaves the toggle off, with no message', (tester) async {
      final SettingsService settings = SettingsService();
      await settings.setShareCategorisationNames(true);
      late final Directory documents;
      await tester.runAsync(() async => documents = await getApplicationDocumentsDirectory());
      File('${documents.path}/outbox.json').writeAsStringSync('{not json');
      await pumpWithRealIO(tester, MaterialApp(home: AboutPage(services: makeServices(settings: settings), version: '1', buildNumber: '1')));
      await settleRealIO(tester);
      expect(tester.widget<SwitchListTile>(find.byKey(shareKey)).value, isTrue);

      await tester.tap(find.text('Help improve categorisation'));
      await settleRealIO(tester);

      expect(await settings.getShareCategorisationNames(), isFalse);
      expect(tester.widget<SwitchListTile>(find.byKey(shareKey)).value, isFalse);
      expect(find.textContaining("Couldn't change"), findsNothing);
    });

    testWidgets('meets the accessibility guidelines', (tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpAbout(tester, makeServices());

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}
