import 'dart:async';

import 'package:flutter/foundation.dart';

import 'error_reporting_service.dart';
import 'settings_service.dart';

/// Every capability that sits behind the paywall. Pages ask [EntitlementService.has] and never
/// look at purchase state any other way (constitution Principle V), so a new paid feature is one
/// new value here. Today a single annual subscription unlocks all of them.
enum Feature { adFree, moreIcons, listPrediction, recipes, mealPlanner }

extension FeatureLabel on Feature {
  String get label => switch (this) {
        Feature.adFree => 'No ads',
        Feature.moreIcons => 'More icons and colours',
        Feature.listPrediction => 'Smart item suggestions',
        Feature.recipes => 'Recipes',
        Feature.mealPlanner => 'Meal planner',
      };
}

/// What the paywall tells the user about the subscription. The real price and trial come from
/// Play ([OfferSource]); [standard] (14 days free, then £25 a year, the terms the Play base plan is
/// created with) is what the paywall shows until Play has answered, or when it cannot (no network,
/// no Play, product not set up), so the screen is never blank.
class PaywallOffer {
  const PaywallOffer({required this.trialDays, required this.yearlyPrice});

  static const PaywallOffer standard = PaywallOffer(trialDays: 14, yearlyPrice: '£25');

  final int trialDays;
  final String yearlyPrice;

  /// False when the Play plan has no free trial, so the paywall must not promise one.
  bool get hasTrial => trialDays > 0;

  @override
  bool operator ==(Object other) =>
      other is PaywallOffer && other.trialDays == trialDays && other.yearlyPrice == yearlyPrice;

  @override
  int get hashCode => Object.hash(trialDays, yearlyPrice);
}

/// Implemented by a [PurchaseProvider] that can tell the app the real subscription terms.
abstract class OfferSource {
  /// The terms Play will actually charge, or null when it has no such subscription. Throws
  /// [BillingUnavailableException] when Play cannot be used right now.
  Future<PaywallOffer?> currentOffer();
}

/// [unavailable]: Google Play answered but cannot sell the subscription right now (no Play on the
/// device, or the product is not set up / not offered to this build or account). Not a connection
/// problem, so the paywall must not tell the user to check theirs. [failed]: anything else,
/// usually no connection.
enum PurchaseOutcome { success, cancelled, nothingToRestore, unavailable, pending, failed }

/// The store behind the paywall (Play Billing in production). Kept as a seam so the paywall can
/// be built and tested before any external account exists; see [StubPurchaseProvider].
abstract class PurchaseProvider {
  /// Starts the annual-subscription purchase. Returns when the entitlement lapses, or null if the
  /// user cancelled. Throws on a billing failure (offline, store unavailable).
  Future<DateTime?> purchaseAnnual();

  /// Returns when an existing entitlement lapses, or null if the account has none. Throws on failure.
  Future<DateTime?> restore();
}

/// Play Billing is not usable right now: no Play Store or Play Services on the device, Play not
/// reachable, or the subscription product is not set up. Not an app bug, so it is never reported.
class BillingUnavailableException implements Exception {
  const BillingUnavailableException([this.reason = 'Google Play billing is not available']);
  final String reason;

  @override
  String toString() => 'BillingUnavailableException: $reason';
}

/// Play accepted the purchase but the payment is not confirmed yet (a slow payment method). Not an
/// error: premium unlocks by itself once Play confirms it.
class BillingPendingException implements Exception {
  const BillingPendingException();

  @override
  String toString() => 'BillingPendingException';
}

/// Play answered, and the answer was an error.
class BillingException implements Exception {
  const BillingException(this.message);
  final String message;

  @override
  String toString() => 'BillingException: $message';
}

/// Development stand-in: "purchases" succeed immediately and cost nothing. MUST be replaced by the
/// real Play Billing provider before release (RELEASE-CHECKLIST.md §7).
class StubPurchaseProvider implements PurchaseProvider {
  StubPurchaseProvider({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;

  @override
  Future<DateTime?> purchaseAnnual() async => _now().add(const Duration(days: 365));

  @override
  Future<DateTime?> restore() async => null;
}

/// Single source of truth for "has this user paid". The result is cached locally with its expiry,
/// so a paying user never sees ads while offline; the premium features themselves still need a
/// connection for their own data and say so when they cannot reach the server.
class EntitlementService {
  EntitlementService({
    required PurchaseProvider provider,
    required SettingsService settings,
    DateTime Function()? now,
    ErrorReporter? onError,
    PaywallOffer offer = PaywallOffer.standard,
  })  : _offer = ValueNotifier<PaywallOffer>(offer),
        _provider = provider,
        _settings = settings,
        _now = now ?? DateTime.now,
        _onError = onError;

  final ValueNotifier<PaywallOffer> _offer;
  final PurchaseProvider _provider;
  final SettingsService _settings;
  final DateTime Function() _now;
  final ErrorReporter? _onError;

  final ValueNotifier<bool> _isPremium = ValueNotifier<bool>(false);
  DateTime? _premiumUntil;

  ValueListenable<bool> get isPremiumListenable => _isPremium;
  bool get isPremium => _isPremium.value;

  /// The terms the paywall shows; changes once Play reports the real ones.
  PaywallOffer get offer => _offer.value;
  ValueListenable<PaywallOffer> get offerListenable => _offer;

  /// Asks Play for the real price and trial and publishes them. Never throws: when Play cannot be
  /// reached (no network, no Play, product not set up) the paywall keeps the terms it has, and only
  /// a genuine error is reported.
  Future<void> refreshOffer() async {
    final PurchaseProvider provider = _provider;
    if (provider is! OfferSource) return;
    try {
      final PaywallOffer? real = await (provider as OfferSource).currentOffer();
      if (real != null) _offer.value = real;
    } on BillingUnavailableException {
      // Nothing to learn; the paywall keeps its current terms.
    } on TimeoutException {
      // Offline or Play slow: same.
    } catch (e, st) {
      _onError?.call(e, st, 'entitlement.offer');
    }
  }

  /// Every feature is currently unlocked by the one subscription.
  bool has(Feature feature) => isPremium;

  /// Loads the cached entitlement; call once at startup.
  Future<void> hydrate() async {
    _premiumUntil = await _settings.getPremiumUntil();
    _publish();
  }

  /// Re-checks the cached expiry against the clock. Called when the app comes back to the
  /// foreground and when the user changes tab, so a user whose free trial (or subscription) ended
  /// while the app was open goes back to free without restarting it: every screen listening to
  /// [isPremiumListenable] swaps back to the paywall. Their data is never touched.
  void refresh() => _publish();

  /// Short, non-identifying description of why the last purchase or restore did not complete
  /// (exception type and Play's own message, size-capped). The paywall shows it so a failure that
  /// is not a connection problem can be told apart from one that is; null after a success.
  String? get lastFailureDetail => _lastFailureDetail;
  String? _lastFailureDetail;

  void _noteFailure(Object e) {
    final String text = e is BillingUnavailableException
        ? e.reason
        : e is BillingException
            ? e.message
            : e.runtimeType.toString();
    _lastFailureDetail = text.length > 80 ? text.substring(0, 80) : text;
  }

  Future<PurchaseOutcome> purchase() async {
    _lastFailureDetail = null;
    try {
      final DateTime? until = await _provider.purchaseAnnual();
      if (until == null) return PurchaseOutcome.cancelled;
      await _grant(until);
      return PurchaseOutcome.success;
    } on BillingPendingException {
      return PurchaseOutcome.pending;
    } on BillingUnavailableException catch (e, st) {
      _noteFailure(e);
      _onError?.call(e, st, 'entitlement.purchase');
      return PurchaseOutcome.unavailable;
    } catch (e, st) {
      _noteFailure(e);
      _onError?.call(e, st, 'entitlement.purchase');
      return PurchaseOutcome.failed;
    }
  }

  Future<PurchaseOutcome> restore() async {
    _lastFailureDetail = null;
    try {
      final DateTime? until = await _provider.restore();
      if (until == null) return PurchaseOutcome.nothingToRestore;
      await _grant(until);
      return PurchaseOutcome.success;
    } on BillingUnavailableException catch (e, st) {
      _noteFailure(e);
      _onError?.call(e, st, 'entitlement.restore');
      return PurchaseOutcome.unavailable;
    } catch (e, st) {
      _noteFailure(e);
      _onError?.call(e, st, 'entitlement.restore');
      return PurchaseOutcome.failed;
    }
  }

  Future<void>? _syncing;

  /// Asks the store what the user currently owns, so a subscription that renewed extends the
  /// entitlement and one that was cancelled or lapsed ends it (the store is the truth, a cached
  /// lease is only a convenience). Called on start and on returning to the app. When the store
  /// cannot be reached the user keeps what they have until their lease runs out; only real
  /// errors are reported, not "no Play" or "no network". Calls overlapping share one request.
  Future<void> syncWithStore() => _syncing ??= _syncOnce().whenComplete(() => _syncing = null);

  Future<void> _syncOnce() async {
    // The debug stand-in owns nothing in any store, so asking it would take away what a developer
    // just "bought". Only the real store is allowed to end an entitlement.
    if (_provider is StubPurchaseProvider) return;
    try {
      final DateTime? until = await _provider.restore();
      if (until != null) {
        await _grant(until);
      } else if (_premiumUntil != null) {
        _premiumUntil = null;
        await _settings.setPremiumUntil(null);
        _publish();
      }
    } on BillingUnavailableException {
      // No Play on this device, or the product is not set up: nothing to learn, nothing to report.
    } on TimeoutException {
      // Offline or Play slow: keep what the user has.
    } catch (e, st) {
      _onError?.call(e, st, 'entitlement.sync');
    }
  }

  Future<void> _grant(DateTime until) async {
    _premiumUntil = until;
    await _settings.setPremiumUntil(until);
    _publish();
  }

  void _publish() {
    final DateTime? until = _premiumUntil;
    _isPremium.value = until != null && until.isAfter(_now());
  }
}
