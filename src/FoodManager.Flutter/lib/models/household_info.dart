/// The header every shared-list request carries [HouseholdInfo.deviceSecret] in.
const String deviceSecretHeader = 'X-Device-Secret';

/// This device's identity. Sharing state (`householdId`/`ownerDeviceId`) now
/// lives per-list on `ShoppingList` (spec 006) — this device-wide model
/// holds only its stable `deviceId` and the secret that proves it.
///
/// A `deviceId` alone is not proof: other members of a shared list could
/// learn one. The server registers [deviceSecret] the first time this device
/// calls it and from then on refuses any request for this `deviceId` without
/// it. Both live in the same file, so a backup restores them together.
class HouseholdInfo {
  HouseholdInfo({required this.deviceId, this.deviceSecret = ''});

  factory HouseholdInfo.fromJson(Map<String, dynamic> json) {
    return HouseholdInfo(
      deviceId: json['deviceId'] as String,
      deviceSecret: json['deviceSecret'] as String? ?? '',
    );
  }

  final String deviceId;
  final String deviceSecret;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'deviceId': deviceId,
        'deviceSecret': deviceSecret,
      };
}
