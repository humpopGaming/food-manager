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

  @override
  Future<DateTime?> restore() async {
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
}
