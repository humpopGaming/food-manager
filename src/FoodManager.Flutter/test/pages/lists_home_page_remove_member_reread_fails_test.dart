import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';

import '../test_support.dart';
import 'remove_member_harness.dart';

// Alone in its file: see settleRealIO.
void main() {
  setUp(createTempDocumentsDir);

  testWidgets('the others stay, and the removed person stays gone, when the members re-read fails', (tester) async {
    await removeFirstMember(
      tester,
      page: (services, list) => ListsHomePage(services: services),
      deleteStatus: 204,
      rereadStatus: 500,
    );

    expect(find.text("Sam's phone"), findsNothing);
    expect(find.text("Jordan's tablet"), findsOneWidget);
  });
}
