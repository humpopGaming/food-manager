import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/household_repository.dart';

import '../test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  test('a deviceId is generated and persisted on first read', () async {
    final repo = HouseholdRepository();

    final info = await repo.read();

    expect(info.deviceId, isNotEmpty);
    expect(info.householdId, isNull);
  });

  test('subsequent reads return the same deviceId', () async {
    final repo = HouseholdRepository();

    final first = await repo.read();
    final second = await HouseholdRepository().read();

    expect(second.deviceId, first.deviceId);
  });

  test('householdId defaults to null and can be set and persisted once', () async {
    final repo = HouseholdRepository();
    await repo.read();

    await repo.setHouseholdId('household-123');

    final reloaded = await HouseholdRepository().read();
    expect(reloaded.householdId, 'household-123');
  });
}
