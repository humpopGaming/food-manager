/// This device's identity. Sharing state (`householdId`/`ownerDeviceId`) now
/// lives per-list on `ShoppingList` (spec 006) — this device-wide model
/// holds only its stable `deviceId`.
class HouseholdInfo {
  HouseholdInfo({required this.deviceId});

  factory HouseholdInfo.fromJson(Map<String, dynamic> json) {
    return HouseholdInfo(deviceId: json['deviceId'] as String);
  }

  final String deviceId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'deviceId': deviceId,
      };
}
