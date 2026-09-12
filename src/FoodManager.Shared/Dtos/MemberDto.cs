namespace FoodManager.Shared.Dtos;

public record MemberDto(
    string DeviceId,
    string Label,
    bool IsOwner,
    DateTimeOffset JoinedAt
);
