import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('analyticsEnabled defaults to true', () async {
    expect(await SettingsService().getAnalyticsEnabled(), isTrue);
  });

  test('analyticsEnabled round-trips false', () async {
    final service = SettingsService();
    await service.setAnalyticsEnabled(false);
    expect(await service.getAnalyticsEnabled(), isFalse);
  });

  test('sharing Item names is off by default and independent of analytics', () async {
    final service = SettingsService();
    expect(await service.getShareCategorisationNames(), isFalse);
    await service.setAnalyticsEnabled(false);
    await service.setShareCategorisationNames(true);
    expect(await SettingsService().getShareCategorisationNames(), isTrue);
    expect(await service.getAnalyticsEnabled(), isFalse);
    await service.setShareCategorisationNames(false);
    expect(await service.getShareCategorisationNames(), isFalse);
  });

  test('analyticsDisclosureSeen defaults to false and round-trips true', () async {
    final service = SettingsService();
    expect(await service.getAnalyticsDisclosureSeen(), isFalse);
    await service.setAnalyticsDisclosureSeen(true);
    expect(await service.getAnalyticsDisclosureSeen(), isTrue);
  });

  test('a fresh install is offered the onboarding tour exactly once', () async {
    final service = SettingsService();
    expect(await service.claimOnboardingTour(), isTrue);
    expect(await service.claimOnboardingTour(), isFalse);
  });

  test('someone who used the app before the tour existed is never interrupted by it', () async {
    final service = SettingsService();
    // They acknowledged the first-run analytics notice on an earlier version.
    await service.setAnalyticsDisclosureSeen(true);
    expect(await service.claimOnboardingTour(), isFalse);
    expect(await service.claimOnboardingTour(), isFalse);
  });

  test('item suggestions default to on, showing 5', () async {
    final service = SettingsService();
    expect(await service.getSuggestionsEnabled(), isTrue);
    expect(await service.getSuggestionCount(), 5);
  });

  test('item suggestions can be switched off and back on', () async {
    final service = SettingsService();
    await service.setSuggestionsEnabled(false);
    expect(await service.getSuggestionsEnabled(), isFalse);
    await service.setSuggestionsEnabled(true);
    expect(await service.getSuggestionsEnabled(), isTrue);
  });

  test('suggestion count round-trips and is kept within 0 to 10', () async {
    final service = SettingsService();
    await service.setSuggestionCount(8);
    expect(await service.getSuggestionCount(), 8);
    await service.setSuggestionCount(0);
    expect(await service.getSuggestionCount(), 0);
    await service.setSuggestionCount(99);
    expect(await service.getSuggestionCount(), 10);
    await service.setSuggestionCount(-3);
    expect(await service.getSuggestionCount(), 0);
  });
}
