import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('a deviceId is generated and persisted on first read', () async {
    final HouseholdRepository repo = HouseholdRepository();

    final info = await repo.read();

    expect(info.deviceId, isNotEmpty);
  });

  test('subsequent reads return the same deviceId', () async {
    final HouseholdRepository repo = HouseholdRepository();

    final first = await repo.read();
    final second = await HouseholdRepository().read();

    expect(second.deviceId, first.deviceId);
  });
}
