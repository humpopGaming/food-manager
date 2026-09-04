import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/household_repository.dart' show VoiceLinkStatus;
import 'package:food_manager/services/voice_link_status_store.dart';

import '../test_support.dart';

VoiceLinkStatus _status({bool isStale = false}) => VoiceLinkStatus(
      email: 'alice@example.com',
      name: 'Alice',
      designatedHouseholdId: 'household-7',
      designatedListName: 'Groceries',
      alexaLinked: true,
      signedIn: true,
      isStale: isStale,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(createTempDocumentsDir);

  test('a fresh install has no persisted status', () async {
    expect(await VoiceLinkStatusStore().read(), isNull);
  });

  test('write then read round-trips every stable field', () async {
    final store = VoiceLinkStatusStore();
    await store.write(_status());

    final VoiceLinkStatus? back = await VoiceLinkStatusStore().read();
    expect(back, isNotNull);
    expect(back!.email, 'alice@example.com');
    expect(back.name, 'Alice');
    expect(back.designatedHouseholdId, 'household-7');
    expect(back.designatedListName, 'Groceries');
    expect(back.alexaLinked, isTrue);
    expect(back.signedIn, isTrue);
  });

  test('the transient isStale flag is never persisted', () async {
    await VoiceLinkStatusStore().write(_status(isStale: true));
    expect((await VoiceLinkStatusStore().read())!.isStale, isFalse);
  });

  test('clear() removes the persisted status', () async {
    final store = VoiceLinkStatusStore();
    await store.write(_status());
    await store.clear();
    expect(await store.read(), isNull);
  });
}
