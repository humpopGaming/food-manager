import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/play_billing_provider.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

// The real Play Billing provider behind the paywall, driven through a fake store so no Play Store,
// account or emulator is needed. What Play itself does is checked by hand with a licence tester.

class _FakeStore implements BillingStore {
  bool available = true;
  bool productExists = true;
  bool buyStarts = true;
  Object? failPastPurchases;
  List<PurchaseDetails> past = <PurchaseDetails>[];
  final List<PurchaseDetails> completed = <PurchaseDetails>[];
  int buyCalls = 0;

  /// What the store reports once a purchase is started.
  List<PurchaseDetails> onBuy = <PurchaseDetails>[];
  final StreamController<List<PurchaseDetails>> _controller = StreamController<List<PurchaseDetails>>.broadcast();

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetails?> product(String id) async => productExists
      ? ProductDetails(id: id, title: 'Premium', description: '', price: '£25', rawPrice: 25, currencyCode: 'GBP')
      : null;

  @override
  Stream<List<PurchaseDetails>> get purchases => _controller.stream;

  @override
  Future<bool> buy(ProductDetails product) async {
    buyCalls++;
    if (buyStarts) {
      scheduleMicrotask(() => _controller.add(onBuy));
    }
    return buyStarts;
  }

  @override
  Future<void> complete(PurchaseDetails purchase) async => completed.add(purchase);

  @override
  Future<List<PurchaseDetails>> pastPurchases() async {
    if (failPastPurchases != null) throw failPastPurchases!;
    return past;
  }

  void emit(List<PurchaseDetails> list) => _controller.add(list);
}

PurchaseDetails _purchase(PurchaseStatus status, {String product = 'premium', bool needsComplete = false}) {
  final PurchaseDetails d = PurchaseDetails(
    purchaseID: 'order-1',
    productID: product,
    verificationData: PurchaseVerificationData(localVerificationData: '', serverVerificationData: '', source: 'test'),
    transactionDate: '1',
    status: status,
  );
  d.pendingCompletePurchase = needsComplete;
  return d;
}

void main() {
  realPluginListTests();
  final DateTime now = DateTime.utc(2026, 11, 3);
  late _FakeStore store;
  late PlayBillingProvider provider;

  setUp(() {
    store = _FakeStore();
    provider = PlayBillingProvider(store: store, now: () => now, lease: const Duration(days: 7));
  });

  group('purchaseAnnual', () {
    test('a completed purchase grants a short lease from now and acknowledges the purchase', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.purchased, needsComplete: true)];

      final DateTime? until = await provider.purchaseAnnual();

      expect(until, now.add(const Duration(days: 7)));
      expect(store.completed, hasLength(1), reason: 'an unacknowledged purchase is refunded by Play after 3 days');
    });

    test('the user closing the Play sheet is a cancel, not a failure', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.canceled)];
      expect(await provider.purchaseAnnual(), isNull);
    });

    test('a billing error is thrown so the paywall can say so', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.error)];
      await expectLater(provider.purchaseAnnual(), throwsA(isA<BillingException>()));
    });

    // The Play plugin reports a closed sheet or a declined card as a purchase with NO product id,
    // because no purchase exists. These are what the device actually receives.
    test('a closed Play sheet (plugin sends an empty product id) is a cancel', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.canceled, product: '')];
      expect(await provider.purchaseAnnual().timeout(const Duration(seconds: 2)), isNull);
    });

    test('a declined card (empty product id, error) is thrown, not waited on forever', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.error, product: '')];
      await expectLater(
        provider.purchaseAnnual().timeout(const Duration(seconds: 2)),
        throwsA(isA<BillingException>()),
      );
    });

    test('a pending payment ends the wait with a clear message instead of spinning', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.pending)];
      await expectLater(
        provider.purchaseAnnual().timeout(const Duration(seconds: 2)),
        throwsA(isA<BillingPendingException>()),
      );
    });

    test('ignores events about other products', () async {
      store.onBuy = <PurchaseDetails>[_purchase(PurchaseStatus.purchased, product: 'something-else')];
      await expectLater(
        provider.purchaseAnnual().timeout(const Duration(milliseconds: 100)),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('Play being unavailable, or the product missing, is BillingUnavailableException', () async {
      store.available = false;
      await expectLater(provider.purchaseAnnual(), throwsA(isA<BillingUnavailableException>()));
      store.available = true;
      store.productExists = false;
      await expectLater(provider.purchaseAnnual(), throwsA(isA<BillingUnavailableException>()));
      expect(store.buyCalls, 0);
    });

    test('a purchase that cannot be started is BillingUnavailableException', () async {
      store.buyStarts = false;
      await expectLater(provider.purchaseAnnual(), throwsA(isA<BillingUnavailableException>()));
    });
  });

  group('restore', () {
    test('an active purchase on the account grants a lease', () async {
      store.past = <PurchaseDetails>[_purchase(PurchaseStatus.purchased, needsComplete: true)];

      expect(await provider.restore(), now.add(const Duration(days: 7)));
      expect(store.completed, hasLength(1));
    });

    test('a restored purchase counts', () async {
      store.past = <PurchaseDetails>[_purchase(PurchaseStatus.restored)];
      expect(await provider.restore(), isNotNull);
    });

    test('no purchase, or only unusable ones, is null (nothing to restore)', () async {
      expect(await provider.restore(), isNull);
      store.past = <PurchaseDetails>[
        _purchase(PurchaseStatus.canceled),
        _purchase(PurchaseStatus.error),
        _purchase(PurchaseStatus.pending),
        _purchase(PurchaseStatus.purchased, product: 'something-else'),
      ];
      expect(await provider.restore(), isNull);
    });

    test('a store failure is thrown, never read as "no purchase"', () async {
      store.failPastPurchases = StateError('billing broke');
      await expectLater(provider.restore(), throwsA(isA<StateError>()));
      store.failPastPurchases = null;
      store.available = false;
      await expectLater(provider.restore(), throwsA(isA<BillingUnavailableException>()));
    });
  });

  group('defaultPurchaseProvider', () {
    test('a release build always gets real Play Billing, never the free stand-in', () {
      expect(defaultPurchaseProvider(releaseMode: true), isA<PlayBillingProvider>());
      expect(defaultPurchaseProvider(releaseMode: true), isNot(isA<StubPurchaseProvider>()));
    });

    test('debug and test builds keep the stand-in so the UI can be walked without a Play account', () {
      expect(defaultPurchaseProvider(releaseMode: false), isA<StubPurchaseProvider>());
    });
  });
}

/// The real plugin hands back a list whose runtime type is `List<GooglePlayProductDetails>`.
/// Fakes that build a plain `List<ProductDetails>` hide a type error that crashed every real
/// "Start free trial" tap (`orElse` closure returning `ProductDetails`).
class _PluginWithOffers implements InAppPurchase {
  _PluginWithOffers(this.offers);

  final List<GooglePlayProductDetails> offers;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) async =>
      ProductDetailsResponse(productDetails: offers, notFoundIDs: const <String>[]);

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

List<GooglePlayProductDetails> _offers({required bool withFreeTrial}) {
  PricingPhaseWrapper phase(int micros, String price) => PricingPhaseWrapper(
        billingCycleCount: 1,
        billingPeriod: micros == 0 ? 'P14D' : 'P1Y',
        formattedPrice: price,
        priceAmountMicros: micros,
        priceCurrencyCode: 'GBP',
        recurrenceMode: micros == 0 ? RecurrenceMode.finiteRecurring : RecurrenceMode.infiniteRecurring,
      );
  SubscriptionOfferDetailsWrapper offer(String token, List<PricingPhaseWrapper> phases) =>
      SubscriptionOfferDetailsWrapper(
        basePlanId: 'yearly',
        offerTags: const <String>[],
        offerIdToken: token,
        pricingPhases: phases,
      );
  return GooglePlayProductDetails.fromProductDetails(ProductDetailsWrapper(
    description: '',
    name: 'Food Manager Premium',
    productId: 'premium',
    productType: ProductType.subs,
    title: 'Food Manager Premium',
    subscriptionOfferDetails: <SubscriptionOfferDetailsWrapper>[
      offer('base', <PricingPhaseWrapper>[phase(25000000, '£25.00')]),
      if (withFreeTrial) offer('trial', <PricingPhaseWrapper>[phase(0, 'Free'), phase(25000000, '£25.00')]),
    ],
  ));
}

void realPluginListTests() {
  group('InAppPurchaseBillingStore.product with the real plugin list type', () {
    test('picks the free-trial offer', () async {
      final InAppPurchaseBillingStore store =
          InAppPurchaseBillingStore(iap: _PluginWithOffers(_offers(withFreeTrial: true)));
      final ProductDetails? product = await store.product('premium');
      expect(product, isNotNull);
      expect(product!.rawPrice, 0);
    });

    test('with no free-trial offer, falls back to the first offer instead of throwing', () async {
      final InAppPurchaseBillingStore store =
          InAppPurchaseBillingStore(iap: _PluginWithOffers(_offers(withFreeTrial: false)));
      final ProductDetails? product = await store.product('premium');
      expect(product, isNotNull);
      expect(product!.rawPrice, 25);
    });
  });
}
