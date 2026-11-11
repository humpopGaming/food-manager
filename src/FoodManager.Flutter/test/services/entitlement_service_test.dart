import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeProvider implements PurchaseProvider {
  DateTime? purchaseResult;
  DateTime? restoreResult;
  Object? throwOnPurchase;
  Object? throwOnRestore;
  int purchaseCalls = 0;

  @override
  Future<DateTime?> purchaseAnnual() async {
    purchaseCalls++;
    if (throwOnPurchase != null) throw throwOnPurchase!;
    return purchaseResult;
  }

  int restoreCalls = 0;

  @override
  Future<DateTime?> restore() async {
    restoreCalls++;
    await Future<void>.delayed(Duration.zero);
    if (throwOnRestore != null) throw throwOnRestore!;
    return restoreResult;
  }
}

void main() {
  final DateTime now = DateTime.utc(2026, 10, 10);
  late _FakeProvider provider;
  late SettingsService settings;
  late List<String> reported;

  EntitlementService make() => EntitlementService(
        provider: provider,
        settings: settings,
        now: () => now,
        onError: (Object e, StackTrace? s, String ctx) => reported.add(ctx),
      );

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    provider = _FakeProvider();
    settings = SettingsService();
    reported = <String>[];
  });

  test('a fresh install is not premium and every feature is gated off', () async {
    final EntitlementService service = make();
    await service.hydrate();
    expect(service.isPremium, isFalse);
    for (final Feature f in Feature.values) {
      expect(service.has(f), isFalse, reason: '$f');
    }
  });

  test('a successful purchase unlocks every feature and persists across a restart', () async {
    provider.purchaseResult = now.add(const Duration(days: 365));
    final EntitlementService service = make();
    await service.hydrate();

    expect(await service.purchase(), PurchaseOutcome.success);
    expect(service.isPremium, isTrue);
    for (final Feature f in Feature.values) {
      expect(service.has(f), isTrue, reason: '$f');
    }

    final EntitlementService restarted = make();
    await restarted.hydrate();
    expect(restarted.isPremium, isTrue);
  });

  test('a cancelled purchase leaves the user free and is not an error', () async {
    provider.purchaseResult = null;
    final EntitlementService service = make();
    expect(await service.purchase(), PurchaseOutcome.cancelled);
    expect(service.isPremium, isFalse);
    expect(reported, isEmpty);
  });

  test('a failing purchase (e.g. offline) reports failed, stays free and does not crash', () async {
    provider.throwOnPurchase = StateError('billing unavailable');
    final EntitlementService service = make();
    expect(await service.purchase(), PurchaseOutcome.failed);
    expect(service.lastFailureDetail, 'StateError');
    expect(service.isPremium, isFalse);
    expect(reported, <String>['entitlement.purchase']);
  });

  test('Play being unable to sell the subscription is unavailable, not a connection failure', () async {
    provider.throwOnPurchase = const BillingUnavailableException('The subscription is not set up in Google Play');
    final EntitlementService service = make();
    expect(await service.purchase(), PurchaseOutcome.unavailable);
    expect(service.lastFailureDetail, 'The subscription is not set up in Google Play');
    expect(service.isPremium, isFalse);
    expect(reported, <String>['entitlement.purchase']);
  });

  test('an expired cached entitlement is not premium', () async {
    await settings.setPremiumUntil(now.subtract(const Duration(days: 1)));
    final EntitlementService service = make();
    await service.hydrate();
    expect(service.isPremium, isFalse);
  });

  test('restore recovers an entitlement; nothing to restore is reported as such', () async {
    final EntitlementService service = make();
    expect(await service.restore(), PurchaseOutcome.nothingToRestore);
    expect(service.isPremium, isFalse);

    provider.restoreResult = now.add(const Duration(days: 200));
    expect(await service.restore(), PurchaseOutcome.success);
    expect(service.isPremium, isTrue);
  });

  test('a failing restore reports failed and keeps any existing cached entitlement', () async {
    await settings.setPremiumUntil(now.add(const Duration(days: 30)));
    final EntitlementService service = make();
    await service.hydrate();
    provider.throwOnRestore = StateError('offline');

    expect(await service.restore(), PurchaseOutcome.failed);
    expect(service.isPremium, isTrue);
  });

  test('listeners are notified when premium status changes', () async {
    provider.purchaseResult = now.add(const Duration(days: 365));
    final EntitlementService service = make();
    int notified = 0;
    service.isPremiumListenable.addListener(() => notified++);
    await service.purchase();
    expect(notified, 1);
  });

  group('the 14 day free trial ends', () {
    late DateTime clock;
    const Duration trial = Duration(days: 14);

    EntitlementService makeWithClock() => EntitlementService(
          provider: provider,
          settings: settings,
          now: () => clock,
          onError: (Object e, StackTrace? s, String ctx) => reported.add(ctx),
        );

    setUp(() => clock = now);

    test('a user whose trial has run its 14 days is back to free, with every feature locked again', () async {
      provider.purchaseResult = now.add(trial);
      final EntitlementService service = makeWithClock();
      await service.hydrate();
      await service.purchase();
      expect(service.isPremium, isTrue);

      clock = now.add(trial).add(const Duration(seconds: 1));
      service.refresh();

      expect(service.isPremium, isFalse);
      for (final Feature f in Feature.values) {
        expect(service.has(f), isFalse, reason: '$f is locked again');
      }
    });

    test('until the last second of the 14 days the user keeps everything', () async {
      provider.purchaseResult = now.add(trial);
      final EntitlementService service = makeWithClock();
      await service.hydrate();
      await service.purchase();

      clock = now.add(trial).subtract(const Duration(seconds: 1));
      service.refresh();
      expect(service.isPremium, isTrue);
    });

    test('the change is announced once, so screens swap back by themselves', () async {
      provider.purchaseResult = now.add(trial);
      final EntitlementService service = makeWithClock();
      await service.hydrate();
      await service.purchase();
      final List<bool> seen = <bool>[];
      service.isPremiumListenable.addListener(() => seen.add(service.isPremium));

      service.refresh(); // nothing has changed yet
      expect(seen, isEmpty);

      clock = now.add(trial).add(const Duration(hours: 1));
      service.refresh();
      service.refresh();
      expect(seen, <bool>[false]);
    });

    test('closing and reopening the app after the trial has ended starts the user as free', () async {
      provider.purchaseResult = now.add(trial);
      final EntitlementService first = makeWithClock();
      await first.hydrate();
      await first.purchase();

      clock = now.add(trial).add(const Duration(days: 3));
      final EntitlementService reopened = makeWithClock();
      await reopened.hydrate();
      expect(reopened.isPremium, isFalse);
    });

    test('a user who let the trial lapse can subscribe again', () async {
      provider.purchaseResult = now.add(trial);
      final EntitlementService service = makeWithClock();
      await service.hydrate();
      await service.purchase();
      clock = now.add(trial).add(const Duration(days: 1));
      service.refresh();
      expect(service.isPremium, isFalse);

      provider.purchaseResult = clock.add(const Duration(days: 365));
      expect(await service.purchase(), PurchaseOutcome.success);
      expect(service.isPremium, isTrue);
    });
  });

  group('syncWithStore', () {
    test('an active purchase on the store extends the entitlement', () async {
      provider.restoreResult = now.add(const Duration(days: 7));
      final EntitlementService service = make();
      await service.hydrate();

      await service.syncWithStore();

      expect(service.isPremium, isTrue);
      expect(await settings.getPremiumUntil(), now.add(const Duration(days: 7)));
    });

    test('the store reporting no purchase takes premium away, even with a long cached lease', () async {
      await settings.setPremiumUntil(now.add(const Duration(days: 300)));
      final EntitlementService service = make();
      await service.hydrate();
      expect(service.isPremium, isTrue);
      provider.restoreResult = null;

      await service.syncWithStore();

      expect(service.isPremium, isFalse);
      expect(await settings.getPremiumUntil(), isNull);
    });

    test('a store failure keeps what the user already has and reports a real error', () async {
      await settings.setPremiumUntil(now.add(const Duration(days: 3)));
      final EntitlementService service = make();
      await service.hydrate();
      provider.throwOnRestore = StateError('billing broke');

      await service.syncWithStore();

      expect(service.isPremium, isTrue);
      expect(reported, <String>['entitlement.sync']);
    });

    test('Play being unavailable or the network being down is not reported', () async {
      await settings.setPremiumUntil(now.add(const Duration(days: 3)));
      final EntitlementService service = make();
      await service.hydrate();
      for (final Object e in <Object>[const BillingUnavailableException(), TimeoutException('slow')]) {
        provider.throwOnRestore = e;
        await service.syncWithStore();
      }

      expect(service.isPremium, isTrue);
      expect(reported, isEmpty);
    });

    test('the debug stand-in is never asked, so a developer keeps what they "bought"', () async {
      await settings.setPremiumUntil(now.add(const Duration(days: 300)));
      final EntitlementService service = EntitlementService(
        provider: StubPurchaseProvider(now: () => now),
        settings: settings,
        now: () => now,
      );
      await service.hydrate();

      await service.syncWithStore();

      expect(service.isPremium, isTrue);
    });

    test('two syncs at once make one call to the store', () async {
      provider.restoreResult = now.add(const Duration(days: 7));
      final EntitlementService service = make();
      await service.hydrate();

      await Future.wait(<Future<void>>[service.syncWithStore(), service.syncWithStore()]);

      expect(provider.restoreCalls, 1);
    });
  });
}
