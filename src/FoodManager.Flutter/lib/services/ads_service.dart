import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'error_reporting_service.dart';

/// What the consent step decided.
class AdsConsentResult {
  const AdsConsentResult({required this.canRequestAds, required this.privacyOptionsRequired});

  /// Ads may be requested: consent was given, is not needed here, or was given on an earlier run.
  final bool canRequestAds;

  /// The user is in a region (UK/EU) where they must be able to reopen the consent choices.
  final bool privacyOptionsRequired;

  static const AdsConsentResult none = AdsConsentResult(canRequestAds: false, privacyOptionsRequired: false);
}

/// Seam over the Google Mobile Ads SDK (consent form via UMP, then SDK start), so the shell and the
/// tests never touch the plugin. [GoogleAdsPlatform] is the real thing.
abstract class AdsPlatform {
  /// Updates consent, shows the consent form if the user must answer, and, if ads may be requested,
  /// starts the ads SDK. Throws on an unexpected failure; being offline is not a failure (it falls back to
  /// consent given on an earlier run).
  Future<AdsConsentResult> gatherConsentAndStart();

  /// Reopens the consent choices (the "Ad privacy" row in Settings).
  Future<void> showPrivacyOptions();
}

/// Never shows an ad and never touches the plugin. Debug builds and `flutter test` use it.
class NoAdsPlatform implements AdsPlatform {
  const NoAdsPlatform();

  @override
  Future<AdsConsentResult> gatherConsentAndStart() async => AdsConsentResult.none;

  @override
  Future<void> showPrivacyOptions() async {}
}

class GoogleAdsPlatform implements AdsPlatform {
  const GoogleAdsPlatform();

  @override
  Future<AdsConsentResult> gatherConsentAndStart() async {
    final ConsentInformation info = ConsentInformation.instance;
    final Completer<void> updated = Completer<void>();
    // Offline or a Google error: the failure callback fires and we carry on with whatever consent
    // state an earlier run stored. Ads then only load if that earlier state allows them.
    info.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => updated.complete(),
      (FormError _) => updated.complete(),
    );
    await updated.future.timeout(const Duration(seconds: 10), onTimeout: () {});

    final Completer<void> formDone = Completer<void>();
    unawaited(ConsentForm.loadAndShowConsentFormIfRequired((FormError? _) {
      if (!formDone.isCompleted) formDone.complete();
    }));
    // A consent form that cannot load (no connection) must not hold the app up or block the list.
    await formDone.future.timeout(const Duration(seconds: 30), onTimeout: () {});

    final bool canRequest = await info.canRequestAds();
    if (canRequest) {
      await MobileAds.instance.initialize();
    }
    final bool optionsRequired =
        await info.getPrivacyOptionsRequirementStatus() == PrivacyOptionsRequirementStatus.required;
    return AdsConsentResult(canRequestAds: canRequest, privacyOptionsRequired: optionsRequired);
  }

  @override
  Future<void> showPrivacyOptions() {
    final Completer<void> done = Completer<void>();
    ConsentForm.showPrivacyOptionsForm((FormError? _) {
      if (!done.isCompleted) done.complete();
    });
    return done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
  }
}

/// The ad platform a build uses: real ads in a release build, none in debug and in tests (so an
/// emulator run and `flutter test` never call the plugin). `--dart-define=ADS_IN_DEBUG=true` turns the
/// real platform on in a debug build to look at Google's test ads.
AdsPlatform defaultAdsPlatform({bool releaseMode = kReleaseMode, bool enabledInDebug = const bool.fromEnvironment('ADS_IN_DEBUG')}) =>
    releaseMode || enabledInDebug ? const GoogleAdsPlatform() : const NoAdsPlatform();

/// The banner's ad unit. Only the prod build (`--dart-define=ADMOB_REAL_ADS=true`, set by the deploy
/// workflow for prod) uses the real unit; every other build uses Google's test unit, because
/// tapping your own live ads breaks AdMob's policy and can get the account suspended.
String bannerAdUnitId({bool realAds = const bool.fromEnvironment('ADMOB_REAL_ADS')}) =>
    realAds ? 'ca-app-pub-4858044288211740/8625782167' : 'ca-app-pub-3940256099942544/9214589741';

/// Consent and the ads SDK for free users. Ads are strictly optional: nothing here can block or
/// break the shopping list, and any failure leaves [canRequestAds] false so the app shows its own
/// "Go Premium" promotion instead. Premium users never start it, so they are never asked for consent.
class AdsService {
  AdsService({AdsPlatform? platform, ErrorReporter? onError})
      : _platform = platform ?? defaultAdsPlatform(),
        _onError = onError;

  final AdsPlatform _platform;
  final ErrorReporter? _onError;

  /// True once consent allows ad requests and the SDK has started.
  final ValueNotifier<bool> canRequestAds = ValueNotifier<bool>(false);

  /// True when the user can reopen their consent choices (UK/EU).
  final ValueNotifier<bool> privacyOptionsRequired = ValueNotifier<bool>(false);

  Future<void>? _starting;

  /// Runs the consent step and starts the SDK, once. Safe to call on every build of the ad slot.
  /// Retries on the next call only if it failed.
  Future<void> ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    try {
      final AdsConsentResult result = await _platform.gatherConsentAndStart();
      canRequestAds.value = result.canRequestAds;
      privacyOptionsRequired.value = result.privacyOptionsRequired;
    } catch (error, stack) {
      _starting = null; // let a later call try again
      _onError?.call(error, stack, 'ads.start');
    }
  }

  /// Reopens the consent choices; a failure is reported and otherwise ignored.
  Future<void> showPrivacyOptions() async {
    try {
      await _platform.showPrivacyOptions();
      // The answer may have changed what is allowed.
      _starting = null;
      await ensureStarted();
    } catch (error, stack) {
      _onError?.call(error, stack, 'ads.privacyOptions');
    }
  }
}
