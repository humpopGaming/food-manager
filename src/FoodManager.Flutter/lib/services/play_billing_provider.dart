import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import 'entitlement_service.dart';

export 'entitlement_service.dart' show BillingException, BillingPendingException, BillingUnavailableException;

/// The Play subscription product id (permanent: Play Console, Monetize with Play, Subscriptions).
const String premiumProductId = 'premium';

/// The few store operations the provider needs, so the logic is tested without a Play Store.
abstract class BillingStore {
  Future<bool> isAvailable();

  /// The subscription's details, or null when Play has no such product.
  Future<ProductDetails?> product(String id);

  /// Every purchase update Play pushes (a purchase in progress, completed, cancelled, failed).
  Stream<List<PurchaseDetails>> get purchases;

  /// Opens Play's purchase sheet. False when it could not be started.
  Future<bool> buy(ProductDetails product);

  /// Acknowledges a purchase. Play refunds one that is not acknowledged within 3 days.
  Future<void> complete(PurchaseDetails purchase);

  /// The purchases currently on the signed-in Play account (an ended subscription is not listed).
  Future<List<PurchaseDetails>> pastPurchases();
}

/// The real store, through the `in_app_purchase` plugin. Thin on purpose: it is checked by hand with
/// a licence tester on a Play-installed build, since no fake can stand in for Play itself.
class InAppPurchaseBillingStore implements BillingStore {
  InAppPurchaseBillingStore({InAppPurchase? iap}) : _iap = iap;

  InAppPurchase? _iap;

  // Looked up on first use, so building the app's services never touches the plugin.
  InAppPurchase get _plugin => _iap ??= InAppPurchase.instance;

  @override
  Future<bool> isAvailable() => _plugin.isAvailable();

  @override
  Future<ProductDetails?> product(String id) async {
    final ProductDetailsResponse response = await _plugin.queryProductDetails(<String>{id});
    final IAPError? error = response.error;
    if (error != null) throw BillingException(error.message);
    if (response.productDetails.isEmpty) return null;
    // Play lists one entry per offer. Take the free-trial offer when there is one (its first phase
    // costs nothing), so a new subscriber gets the 14 days the paywall promises.
    // A plain loop, not `firstWhere(orElse:)`: the plugin's list is really a
    // `List<GooglePlayProductDetails>`, so an `orElse` closure returning `ProductDetails` fails its
    // runtime type check and threw a `_TypeError` on every call, before Play was ever asked.
    for (final ProductDetails d in response.productDetails) {
      if (d.rawPrice == 0) return d;
    }
    return response.productDetails.first;
  }

  @override
  Stream<List<PurchaseDetails>> get purchases => _plugin.purchaseStream;

  @override
  Future<bool> buy(ProductDetails product) =>
      _plugin.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));

  @override
  Future<void> complete(PurchaseDetails purchase) => _plugin.completePurchase(purchase);

  @override
  Future<List<PurchaseDetails>> pastPurchases() async {
    final InAppPurchaseAndroidPlatformAddition android =
        _plugin.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
    final QueryPurchaseDetailsResponse response = await android.queryPastPurchases();
    final IAPError? error = response.error;
    if (error != null) throw BillingException(error.message);
    return response.pastPurchases;
  }
}

/// Play Billing behind the paywall.
///
/// Play does not tell the app when a subscription ends, so an entitlement is a short **lease**:
/// every time Play confirms an active purchase the lease runs [lease] from then, and
/// [EntitlementService.syncWithStore] renews it on each start and return to the app. A subscriber
/// offline keeps premium until the lease ends; a cancelled or lapsed one loses it as soon as Play
/// reports no purchase.
///
/// No server-side check of the purchase token yet: Play's own purchase state on the device is the
/// source of truth. That stops the "tap Go Premium, get it free" case; a rooted phone faking the
/// store is out of scope for v1 (RELEASE-CHECKLIST §7).
class PlayBillingProvider implements PurchaseProvider, OfferSource {
  PlayBillingProvider({
    BillingStore? store,
    this.lease = const Duration(days: 7),
    this.purchaseTimeout = const Duration(minutes: 10),
    DateTime Function()? now,
  })  : _store = store ?? InAppPurchaseBillingStore(),
        _now = now ?? DateTime.now;

  final BillingStore _store;
  final Duration lease;

  /// How long to wait for Play to settle a purchase before giving up (a pending payment can take
  /// longer; it is picked up on the next start).
  final Duration purchaseTimeout;
  final DateTime Function() _now;

  DateTime get _leaseEnd => _now().add(lease);

  bool _isOurs(PurchaseDetails p) => p.productID == premiumProductId;

  bool _isActive(PurchaseDetails p) =>
      _isOurs(p) && (p.status == PurchaseStatus.purchased || p.status == PurchaseStatus.restored);

  Future<void> _acknowledge(PurchaseDetails p) async {
    if (p.pendingCompletePurchase) await _store.complete(p);
  }

  @override
  Future<DateTime?> purchaseAnnual() async {
    if (!await _store.isAvailable()) throw const BillingUnavailableException();
    final ProductDetails? product = await _store.product(premiumProductId);
    if (product == null) throw const BillingUnavailableException('The subscription is not set up in Google Play');

    final Completer<DateTime?> done = Completer<DateTime?>();
    final StreamSubscription<List<PurchaseDetails>> sub =
        _store.purchases.listen((List<PurchaseDetails> updates) async {
      // When the user closes the Play sheet or a card is declined there is no purchase, so the
      // plugin reports that outcome with an empty product id. Those must not be filtered out, or
      // the wait below never ends. Only events naming some other product are ignored.
      for (final PurchaseDetails p in updates.where((PurchaseDetails p) => _isOurs(p) || p.productID.isEmpty)) {
        if (done.isCompleted) return;
        switch (p.status) {
          case PurchaseStatus.pending:
            // Payment is not confirmed yet (slow payment method). Stop waiting rather than spin:
            // syncWithStore picks the purchase up when Play confirms it.
            done.completeError(const BillingPendingException());
          case PurchaseStatus.purchased when p.productID.isEmpty:
            break; // An empty "purchased" carries nothing to grant.
          case PurchaseStatus.purchased:
          case PurchaseStatus.restored:
            try {
              await _acknowledge(p);
              if (!done.isCompleted) done.complete(_leaseEnd);
            } catch (e, st) {
              if (!done.isCompleted) done.completeError(e, st);
            }
          case PurchaseStatus.canceled:
            done.complete(null);
          case PurchaseStatus.error:
            done.completeError(BillingException(p.error?.message ?? 'Google Play reported an error'));
        }
      }
    });
    try {
      if (!await _store.buy(product)) throw const BillingUnavailableException('The purchase could not be started');
      return await done.future.timeout(purchaseTimeout);
    } finally {
      await sub.cancel();
    }
  }

  @override
  Future<PaywallOffer?> currentOffer() async {
    if (!await _store.isAvailable()) throw const BillingUnavailableException();
    final ProductDetails? product = await _store.product(premiumProductId);
    return product == null ? null : paywallOfferFromProduct(product);
  }

  @override
  Future<DateTime?> restore() async {
    if (!await _store.isAvailable()) throw const BillingUnavailableException();
    final List<PurchaseDetails> owned = await _store.pastPurchases();
    final List<PurchaseDetails> active = owned.where(_isActive).toList();
    if (active.isEmpty) return null;
    for (final PurchaseDetails p in active) {
      await _acknowledge(p);
    }
    return _leaseEnd;
  }
}

final RegExp _isoPeriod = RegExp(r'^P(?:(\d+)Y)?(?:(\d+)M)?(?:(\d+)W)?(?:(\d+)D)?$');

/// Days in a Play billing period such as `P14D`, `P2W` or `P1M` (a month counts as 30), or null if
/// it is not one we can read.
int? _periodDays(String period) {
  final RegExpMatch? m = _isoPeriod.firstMatch(period);
  if (m == null) return null;
  int n(int g) => int.tryParse(m.group(g) ?? '') ?? 0;
  return n(1) * 365 + n(2) * 30 + n(3) * 7 + n(4);
}

/// The price and trial Play will actually charge for [product], or null when it is not a Play
/// subscription (or has no recurring price). Play lists one entry per offer, so pass them all as
/// [alternatives] and the free-trial offer is used when there is one, as the purchase does.
PaywallOffer? paywallOfferFromProduct(ProductDetails product, {List<ProductDetails>? alternatives}) {
  GooglePlayProductDetails? subscription(ProductDetails d) =>
      d is GooglePlayProductDetails && d.subscriptionIndex != null && d.productDetails.subscriptionOfferDetails != null
          ? d
          : null;
  List<PricingPhaseWrapper> phases(GooglePlayProductDetails d) =>
      d.productDetails.subscriptionOfferDetails![d.subscriptionIndex!].pricingPhases;

  final Iterable<GooglePlayProductDetails> candidates =
      (alternatives ?? <ProductDetails>[product]).map(subscription).whereType<GooglePlayProductDetails>();
  if (candidates.isEmpty) return null;
  bool hasFreePhase(GooglePlayProductDetails d) => phases(d).any((PricingPhaseWrapper p) => p.priceAmountMicros == 0);
  final GooglePlayProductDetails chosen = candidates.firstWhere(hasFreePhase, orElse: () => candidates.first);

  final List<PricingPhaseWrapper> all = phases(chosen);
  final Iterable<PricingPhaseWrapper> recurring =
      all.where((PricingPhaseWrapper p) => p.recurrenceMode == RecurrenceMode.infiniteRecurring);
  if (recurring.isEmpty) return null;
  final PricingPhaseWrapper paid = recurring.first;
  final PricingPhaseWrapper? free = all.cast<PricingPhaseWrapper?>().firstWhere(
        (PricingPhaseWrapper? p) => p!.priceAmountMicros == 0,
        orElse: () => null,
      );
  return PaywallOffer(
      trialDays: free == null ? 0 : (_periodDays(free.billingPeriod) ?? 0), yearlyPrice: paid.formattedPrice);
}

/// The purchase provider a build uses. A release build is always real Play Billing, so the free
/// stand-in can never ship; debug and test builds keep the stand-in so screens can be walked on an
/// emulator that cannot buy anything.
PurchaseProvider defaultPurchaseProvider({bool releaseMode = kReleaseMode}) =>
    releaseMode ? PlayBillingProvider() : StubPurchaseProvider();
