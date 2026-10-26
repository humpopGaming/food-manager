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

/// What the paywall tells the user about the subscription. Play Billing's own price and trial
/// terms replace [standard] in P7; until then these are the intended terms (14 days free, then
/// £25 a year) so the paywall and the store listing say the same thing.
class PaywallOffer {
  const PaywallOffer({required this.trialDays, required this.yearlyPrice, required this.monthlyEquivalent});

  static const PaywallOffer standard = PaywallOffer(trialDays: 14, yearlyPrice: '£25', monthlyEquivalent: '£2.08');

  final int trialDays;
  final String yearlyPrice;
  final String monthlyEquivalent;
}

enum PurchaseOutcome { success, cancelled, nothingToRestore, failed }

/// The store behind the paywall (Play Billing in production). Kept as a seam so the paywall can
/// be built and tested before any external account exists; see [StubPurchaseProvider].
abstract class PurchaseProvider {
  /// Starts the annual-subscription purchase. Returns when the entitlement lapses, or null if the
  /// user cancelled. Throws on a billing failure (offline, store unavailable).
  Future<DateTime?> purchaseAnnual();

  /// Returns when an existing entitlement lapses, or null if the account has none. Throws on failure.
  Future<DateTime?> restore();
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
    this.offer = PaywallOffer.standard,
  })  : _provider = provider,
        _settings = settings,
        _now = now ?? DateTime.now,
        _onError = onError;

  final PaywallOffer offer;
  final PurchaseProvider _provider;
  final SettingsService _settings;
  final DateTime Function() _now;
  final ErrorReporter? _onError;

  final ValueNotifier<bool> _isPremium = ValueNotifier<bool>(false);
  DateTime? _premiumUntil;

  ValueListenable<bool> get isPremiumListenable => _isPremium;
  bool get isPremium => _isPremium.value;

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

  Future<PurchaseOutcome> purchase() async {
    try {
      final DateTime? until = await _provider.purchaseAnnual();
      if (until == null) return PurchaseOutcome.cancelled;
      await _grant(until);
      return PurchaseOutcome.success;
    } catch (e, st) {
      _onError?.call(e, st, 'entitlement.purchase');
      return PurchaseOutcome.failed;
    }
  }

  Future<PurchaseOutcome> restore() async {
    try {
      final DateTime? until = await _provider.restore();
      if (until == null) return PurchaseOutcome.nothingToRestore;
      await _grant(until);
      return PurchaseOutcome.success;
    } catch (e, st) {
      _onError?.call(e, st, 'entitlement.restore');
      return PurchaseOutcome.failed;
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
