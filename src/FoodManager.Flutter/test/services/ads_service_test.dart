import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/ads_service.dart';

class _FakePlatform implements AdsPlatform {
  _FakePlatform(this.result, {this.fail = false});
  AdsConsentResult result;
  bool fail;
  int starts = 0;
  int optionsShown = 0;

  @override
  Future<AdsConsentResult> gatherConsentAndStart() async {
    starts++;
    if (fail) throw StateError('boom');
    return result;
  }

  @override
  Future<void> showPrivacyOptions() async => optionsShown++;
}

void main() {
  test('starts once however many times it is asked', () async {
    final _FakePlatform p = _FakePlatform(const AdsConsentResult(canRequestAds: true, privacyOptionsRequired: true));
    final AdsService ads = AdsService(platform: p);
    await Future.wait(<Future<void>>[ads.ensureStarted(), ads.ensureStarted()]);
    await ads.ensureStarted();
    expect(p.starts, 1);
    expect(ads.canRequestAds.value, isTrue);
    expect(ads.privacyOptionsRequired.value, isTrue);
  });

  test('a failure is reported, leaves ads off, and the next call retries', () async {
    final _FakePlatform p = _FakePlatform(AdsConsentResult.none, fail: true);
    final List<String> reported = <String>[];
    final AdsService ads = AdsService(platform: p, onError: (Object e, StackTrace? s, String ctx) => reported.add(ctx));
    await ads.ensureStarted();
    expect(ads.canRequestAds.value, isFalse);
    expect(reported, <String>['ads.start']);

    p.fail = false;
    p.result = const AdsConsentResult(canRequestAds: true, privacyOptionsRequired: false);
    await ads.ensureStarted();
    expect(ads.canRequestAds.value, isTrue);
    expect(p.starts, 2);
  });

  test('consent refused or not given leaves ads off without an error', () async {
    final List<String> reported = <String>[];
    final AdsService ads = AdsService(
        platform: _FakePlatform(AdsConsentResult.none), onError: (Object e, StackTrace? s, String ctx) => reported.add(ctx));
    await ads.ensureStarted();
    expect(ads.canRequestAds.value, isFalse);
    expect(reported, isEmpty);
  });

  test('reopening the privacy options re-runs the consent step', () async {
    final _FakePlatform p = _FakePlatform(AdsConsentResult.none);
    final AdsService ads = AdsService(platform: p);
    await ads.ensureStarted();
    p.result = const AdsConsentResult(canRequestAds: true, privacyOptionsRequired: true);
    await ads.showPrivacyOptions();
    expect(p.optionsShown, 1);
    expect(ads.canRequestAds.value, isTrue);
  });

  test('debug and test builds use no ads platform; release uses the real one', () {
    expect(defaultAdsPlatform(releaseMode: false, enabledInDebug: false), isA<NoAdsPlatform>());
    expect(defaultAdsPlatform(releaseMode: true), isA<GoogleAdsPlatform>());
    expect(defaultAdsPlatform(releaseMode: false, enabledInDebug: true), isA<GoogleAdsPlatform>());
  });

  test('only the prod build uses the real banner unit', () {
    expect(bannerAdUnitId(realAds: true), 'ca-app-pub-4858044288211740/8625782167');
    expect(bannerAdUnitId(realAds: false), startsWith('ca-app-pub-3940256099942544/'));
  });
}
