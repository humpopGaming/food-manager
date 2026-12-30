import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/shopping_list_page.dart';

import '../test_support.dart';
import 'remove_member_harness.dart';

// Alone in its file: see settleRealIO.
void main() {
  setUp(createTempDocumentsDir);

  testWidgets('removing someone from a household the server no longer has empties the sheet (#152)', (tester) async {
    await removeFirstMember(
      tester,
      page: (services, list) => ShoppingListPage(services: services, list: list),
      deleteStatus: 404,
      rereadStatus: 404,
    );

    expect(find.text("Sam's phone"), findsNothing);
    expect(find.text("Jordan's tablet"), findsNothing);
  });
}
