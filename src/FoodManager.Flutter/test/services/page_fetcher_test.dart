import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/page_fetcher.dart';

void main() {
  group('HttpPageFetcher.defaultUserAgent', () {
    test('gives recipe sites a URL to find out who is fetching and to contact us', () {
      expect(HttpPageFetcher.defaultUserAgent, contains('https://foodmanager.online'));
    });

    test('still starts with the product token robots.txt rules are matched against', () {
      expect(HttpPageFetcher.defaultUserAgent, startsWith('FoodManagerApp/'));
    });
  });
}
