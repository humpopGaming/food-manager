namespace FoodManager.Shared.Dtos;

/// <summary>One member of a shared list. <see cref="MemberId"/> is the membership's own random id,
/// never the member's device id: a device id is half of what proves who a phone is, so it is never
/// shown to other members.</summary>
public record MemberDto(
    string MemberId,
    string Label,
    bool IsOwner,
    DateTimeOffset JoinedAt,
    bool IsYou
);
