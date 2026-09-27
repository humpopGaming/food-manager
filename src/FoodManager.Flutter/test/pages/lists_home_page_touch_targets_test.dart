import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/lists_home_page.dart';
import 'package:food_manager/services/app_services.dart';

import '../test_support.dart';

void main() {
  setUp(createTempDocumentsDir);

  // Bug #12 (2026-09-26 QA pass): the "⋮" context menu button measured
  // 36x40dp on a real device, under Android's 48dp minimum tap target.
  testWidgets('the context menu ("⋮") button is at least 48dp in both dimensions', (tester) async {
    final AppServices services = AppServices();
    await pumpWithRealIO(tester, MaterialApp(home: ListsHomePage(services: services)));

    final Size size = tester.getSize(find.byIcon(Icons.more_vert));
    // The icon itself is smaller than its tappable ancestor — measure the
    // actual hit-testable footprint, not the glyph.
    final Size buttonSize = tester.getSize(
      find.ancestor(of: find.byIcon(Icons.more_vert), matching: find.byType(SizedBox)).first,
    );
    expect(size.width, greaterThan(0));
    expect(buttonSize.width, greaterThanOrEqualTo(48));
    expect(buttonSize.height, greaterThanOrEqualTo(48));
  });
}
