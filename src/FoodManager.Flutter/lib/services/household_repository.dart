import 'package:uuid/uuid.dart';

import '../models/household_info.dart';
import 'json_store.dart';

/// Persists this device's stable identity (`household.json`): a `deviceId`
/// generated once on first read. Per-list sharing state now lives on
/// `ShoppingList` (spec 006, `ListRepository.setHouseholdId`) — this
/// repository no longer tracks a device-wide `householdId`.
class HouseholdRepository {
  HouseholdRepository()
      : _store = JsonStore(
          fileName: 'household.json',
          seedAssetPath: 'assets/data/household.json',
        );

  static const Uuid _uuid = Uuid();

  final JsonStore _store;

  Future<HouseholdInfo> read() {
    return _store.update((Map<String, dynamic> doc) async {
      String? deviceId = doc['deviceId'] as String?;
      if (deviceId == null) {
        deviceId = _uuid.v4();
        doc['deviceId'] = deviceId;
      }
      return HouseholdInfo(deviceId: deviceId);
    });
  }
}
