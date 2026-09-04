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

  test('analyticsDisclosureSeen defaults to false and round-trips true', () async {
    final service = SettingsService();
    expect(await service.getAnalyticsDisclosureSeen(), isFalse);
    await service.setAnalyticsDisclosureSeen(true);
    expect(await service.getAnalyticsDisclosureSeen(), isTrue);
  });
}
