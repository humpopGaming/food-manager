import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/feature_tips_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<FeatureTipsService> ready() async {
    final FeatureTipsService tips = FeatureTipsService();
    await tips.hydrate();
    return tips;
  }

  test('a new user sees a tip for a feature they have never used, one at a time', () async {
    final FeatureTipsService tips = await ready();
    final FeatureTip? tip = tips.tipFor(TipScreen.list, hasItems: true);
    expect(tip, isNotNull);
    expect(tip!.screen, TipScreen.list);
  });

  test('tips about items wait until the list has items', () async {
    final FeatureTipsService tips = await ready();
    final FeatureTip? tip = tips.tipFor(TipScreen.list, hasItems: false);
    expect(tip!.needsItems, isFalse);
  });

  test('using a feature retires its tip for good, and the next unused feature is suggested', () async {
    final FeatureTipsService tips = await ready();
    final FeatureTip first = tips.tipFor(TipScreen.list, hasItems: true)!;
    await tips.markUsed(first.feature);
    final FeatureTip? next = tips.tipFor(TipScreen.list, hasItems: true);
    expect(next?.feature, isNot(first.feature));

    final FeatureTipsService later = await ready();
    expect(later.tipFor(TipScreen.list, hasItems: true)?.feature, next?.feature);
  });

  test('closing a tip hides it for good', () async {
    final FeatureTipsService tips = await ready();
    final FeatureTip first = tips.tipFor(TipScreen.categories)!;
    await tips.dismiss(first.feature);
    expect(tips.tipFor(TipScreen.categories), isNull);
  });

  test('once every feature on a screen is used, that screen shows no tip', () async {
    final FeatureTipsService tips = await ready();
    for (final FeatureTip t in featureTips.where((FeatureTip t) => t.screen == TipScreen.listsHome)) {
      await tips.markUsed(t.feature);
    }
    expect(tips.tipFor(TipScreen.listsHome), isNull);
  });

  test('tips can be turned off and back on, and the choice is kept', () async {
    final FeatureTipsService tips = await ready();
    expect(tips.enabled, isTrue);
    await tips.setEnabled(false);
    expect(tips.tipFor(TipScreen.list, hasItems: true), isNull);

    final FeatureTipsService later = await ready();
    expect(later.enabled, isFalse);
    await later.setEnabled(true);
    expect(later.tipFor(TipScreen.list, hasItems: true), isNotNull);
  });

  test('a feature can be skipped for this screen, e.g. Alexa when already connected', () async {
    final FeatureTipsService tips = await ready();
    for (final FeatureTip t in featureTips.where((FeatureTip t) => t.screen == TipScreen.list)) {
      if (t.feature != AppFeature.voice) await tips.markUsed(t.feature);
    }
    expect(tips.tipFor(TipScreen.list, hasItems: true)?.feature, AppFeature.voice);
    expect(tips.tipFor(TipScreen.list, hasItems: true, skip: <AppFeature>{AppFeature.voice}), isNull);
  });

  test('every tip says something', () {
    for (final FeatureTip t in featureTips) {
      expect(t.text.trim(), isNotEmpty);
    }
    expect(featureTips.map((FeatureTip t) => t.feature).toSet().length, featureTips.length);
  });
}
