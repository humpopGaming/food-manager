/// This device's sharing state. `householdId` is null until the device's
/// list is shared or it joins one — absent/default means fully local, zero
/// server calls (FR-006).
class HouseholdInfo {
  HouseholdInfo({required this.deviceId, this.householdId});

  factory HouseholdInfo.fromJson(Map<String, dynamic> json) {
    return HouseholdInfo(
      deviceId: json['deviceId'] as String,
      householdId: json['householdId'] as String?,
    );
  }

  final String deviceId;
  final String? householdId;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'deviceId': deviceId,
        'householdId': householdId,
      };
}
