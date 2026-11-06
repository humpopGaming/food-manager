import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/play_billing_provider.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

PricingPhaseWrapper _phase(
        String period, int micros, String price, RecurrenceMode mode,
        {int cycles = 1}) =>
    PricingPhaseWrapper(
      billingCycleCount: cycles,
      billingPeriod: period,
      formattedPrice: price,
      priceAmountMicros: micros,
      priceCurrencyCode: 'GBP',
      recurrenceMode: mode,
    );

SubscriptionOfferDetailsWrapper _offer(List<PricingPhaseWrapper> phases,
        {String? offerId}) =>
    SubscriptionOfferDetailsWrapper(
      basePlanId: 'yearly',
      offerId: offerId,
      offerTags: const <String>[],
      offerIdToken: 'token-${offerId ?? 'base'}',
      pricingPhases: phases,
    );

List<GooglePlayProductDetails> _product(
        List<SubscriptionOfferDetailsWrapper> offers) =>
    GooglePlayProductDetails.fromProductDetails(ProductDetailsWrapper(
      description: '',
      name: 'Food Manager Premium',
      productId: premiumProductId,
      productType: ProductType.subs,
      title: 'Food Manager Premium',
      subscriptionOfferDetails: offers,
    ));

final PricingPhaseWrapper _yearly = _phase(
    'P1Y', 25000000, '£25.00', RecurrenceMode.infiniteRecurring,
    cycles: 0);
final PricingPhaseWrapper _trial14 =
    _phase('P14D', 0, 'Free', RecurrenceMode.finiteRecurring);

class _FakeStore implements BillingStore {
  _FakeStore(this.details, {this.available = true, this.error});

  ProductDetails? details;
  bool available;
  Object? error;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<ProductDetails?> product(String id) async {
    if (error != null) throw error!;
    return details;
  }

  @override
  Stream<List<PurchaseDetails>> get purchases =>
      const Stream<List<PurchaseDetails>>.empty();

  @override
  Future<bool> buy(ProductDetails product) async => true;

  @override
  Future<void> complete(PurchaseDetails purchase) async {}

  @override
  Future<List<PurchaseDetails>> pastPurchases() async => <PurchaseDetails>[];
}

void main() {
  group('paywallOfferFromProduct', () {
    test(
        'reads the trial length and the yearly price from the free-trial offer',
        () {
      final ProductDetails p = _product(<SubscriptionOfferDetailsWrapper>[
        _offer(<PricingPhaseWrapper>[_trial14, _yearly], offerId: 'trial'),
      ]).single;
      final PaywallOffer? offer = paywallOfferFromProduct(p);
      expect(offer!.trialDays, 14);
      expect(offer.yearlyPrice, '£25.00');
    });

    test('uses the trial offer even when the plain base plan is listed first',
        () {
      final List<GooglePlayProductDetails> all =
          _product(<SubscriptionOfferDetailsWrapper>[
        _offer(<PricingPhaseWrapper>[_yearly]),
        _offer(<PricingPhaseWrapper>[_trial14, _yearly], offerId: 'trial'),
      ]);
      final PaywallOffer? offer =
          paywallOfferFromProduct(all.first, alternatives: all);
      expect(offer!.trialDays, 14);
    });

    test('a weekly-expressed trial is converted to days', () {
      final ProductDetails p = _product(<SubscriptionOfferDetailsWrapper>[
        _offer(<PricingPhaseWrapper>[
          _phase('P2W', 0, 'Free', RecurrenceMode.finiteRecurring),
          _yearly
        ]),
      ]).single;
      expect(paywallOfferFromProduct(p)!.trialDays, 14);
    });

    test(
        'a plan with no trial has zero trial days and still shows the real price',
        () {
      final ProductDetails p = _product(<SubscriptionOfferDetailsWrapper>[
        _offer(<PricingPhaseWrapper>[_yearly]),
      ]).single;
      final PaywallOffer? offer = paywallOfferFromProduct(p);
      expect(offer!.trialDays, 0);
      expect(offer.hasTrial, isFalse);
      expect(offer.yearlyPrice, '£25.00');
    });

    test('a price in another currency is shown as Play formats it', () {
      final ProductDetails p = _product(<SubscriptionOfferDetailsWrapper>[
        _offer(<PricingPhaseWrapper>[
          _trial14,
          _phase('P1Y', 29990000, '€29.99', RecurrenceMode.infiniteRecurring,
              cycles: 0),
        ]),
      ]).single;
      expect(paywallOfferFromProduct(p)!.yearlyPrice, '€29.99');
    });

    test('anything that is not a Play subscription gives no offer', () {
      final ProductDetails p = ProductDetails(
          id: 'premium',
          title: 't',
          description: '',
          price: '£25',
          rawPrice: 25,
          currencyCode: 'GBP');
      expect(paywallOfferFromProduct(p), isNull);
    });
  });

  group('EntitlementService offer', () {
    late SettingsService settings;
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      settings = SettingsService();
    });

    test('starts on the standard terms so the paywall is never blank', () {
      final EntitlementService s = EntitlementService(
          provider: PlayBillingProvider(store: _FakeStore(null)),
          settings: settings);
      expect(s.offer, PaywallOffer.standard);
    });

    test(
        'replaces the standard terms with what Play reports and tells listeners',
        () async {
      final ProductDetails p = _product(<SubscriptionOfferDetailsWrapper>[
        _offer(<PricingPhaseWrapper>[
          _phase('P7D', 0, 'Free', RecurrenceMode.finiteRecurring),
          _phase('P1Y', 19990000, '£19.99', RecurrenceMode.infiniteRecurring,
              cycles: 0),
        ]),
      ]).single;
      final EntitlementService s = EntitlementService(
          provider: PlayBillingProvider(store: _FakeStore(p)),
          settings: settings);
      int notified = 0;
      s.offerListenable.addListener(() => notified++);
      await s.refreshOffer();
      expect(s.offer.trialDays, 7);
      expect(s.offer.yearlyPrice, '£19.99');
      expect(notified, 1);
    });

    test(
        'keeps the standard terms when Play is not available, and reports nothing',
        () async {
      final List<String> reported = <String>[];
      final EntitlementService s = EntitlementService(
        provider:
            PlayBillingProvider(store: _FakeStore(null, available: false)),
        settings: settings,
        onError: (Object e, StackTrace? st, String ctx) => reported.add(ctx),
      );
      await s.refreshOffer();
      expect(s.offer, PaywallOffer.standard);
      expect(reported, isEmpty);
    });

    test('keeps the standard terms when the product is not set up in Play',
        () async {
      final EntitlementService s = EntitlementService(
          provider: PlayBillingProvider(store: _FakeStore(null)),
          settings: settings);
      await s.refreshOffer();
      expect(s.offer, PaywallOffer.standard);
    });

    test('a Play error keeps the standard terms and is reported', () async {
      final List<String> reported = <String>[];
      final EntitlementService s = EntitlementService(
        provider: PlayBillingProvider(
            store: _FakeStore(null, error: const BillingException('boom'))),
        settings: settings,
        onError: (Object e, StackTrace? st, String ctx) => reported.add(ctx),
      );
      await s.refreshOffer();
      expect(s.offer, PaywallOffer.standard);
      expect(reported, <String>['entitlement.offer']);
    });

    test(
        'a provider that cannot report terms (the debug stand-in) leaves the standard terms',
        () async {
      final EntitlementService s = EntitlementService(
          provider: StubPurchaseProvider(), settings: settings);
      await s.refreshOffer();
      expect(s.offer, PaywallOffer.standard);
    });
  });
}
