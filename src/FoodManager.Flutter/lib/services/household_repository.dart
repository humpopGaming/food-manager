import 'package:uuid/uuid.dart';

import '../models/household_info.dart';
import 'json_store.dart';

/// Persists this device's sharing state (`household.json`): a `deviceId`
/// generated once on first read, and a `householdId` that stays null until
/// the device's list is shared or it joins one (FR-006).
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
      return HouseholdInfo(deviceId: deviceId, householdId: doc['householdId'] as String?);
    });
  }

  Future<void> setHouseholdId(String householdId) {
    return _store.update((Map<String, dynamic> doc) async {
      doc['householdId'] = householdId;
    });
  }
}
