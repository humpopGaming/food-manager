import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/design/premium/ad_slot.dart';

void main() {
  // Open-testing feedback: real ads came out about four times the height of the strip set aside
  // for them above the navigation bar. The banner must fit that strip, never more.
  test('the banner ad requested is the standard 50dp-tall banner', () {
    expect(fmBannerAdSize.height, 50);
    expect(fmBannerAdSize.height, lessThanOrEqualTo(fmAdSlotMaxHeight));
  });
}
