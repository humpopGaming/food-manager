using System.Text.Json;
using FoodManager.Api.Controllers;
using FoodManager.Api.Services;
using FoodManager.Shared.Dtos;
using FoodManager.Shared.Models;
using Microsoft.AspNetCore.Mvc;
using Moq;
using Xunit;

namespace FoodManager.Api.Tests;

/// <summary>#127: an Item's note and Strike-through (and its CheckedAt time) must survive every
/// trip through a shared list, because the app replaces its Items with what the server answers.</summary>
public class SharedItemStateRoundTripTests : IDisposable
{
    private const string DeviceId = "device-1";
    private static readonly Guid Dairy = Guid.Parse("00000000-0001-0001-0001-000000000000");
    private static readonly DateTimeOffset Checked = new(2026, 12, 20, 9, 30, 0, TimeSpan.Zero);
    private static readonly JsonSerializerOptions Web = new(JsonSerializerDefaults.Web);

    private readonly string _tempDir = Path.Combine(Path.GetTempPath(), $"FoodManagerTests_{Guid.NewGuid()}");
    private readonly HouseholdShoppingDataFactory _factory;
    private readonly Mock<IHouseholdRepository> _households = new();
    private readonly Mock<IMembershipRepository> _memberships = new();
    private readonly HouseholdItemsController _items;
    private readonly Guid _householdId = Guid.NewGuid();

    public SharedItemStateRoundTripTests()
    {
        _factory = new HouseholdShoppingDataFactory(_tempDir);
        _households.Setup(h => h.GetByIdAsync(_householdId))
            .ReturnsAsync(new Household { Id = _householdId, CreatedAt = DateTimeOffset.UtcNow });
        _memberships.Setup(m => m.ExistsAsync(_householdId, DeviceId)).ReturnsAsync(true);
        _items = new HouseholdItemsController(_households.Object, _memberships.Object, _factory, TestDevices.AllowAll().Object);
    }

    public void Dispose()
    {
        if (Directory.Exists(_tempDir))
            Directory.Delete(_tempDir, recursive: true);
    }

    /// <summary>The response as the app reads it off the wire.</summary>
    private static JsonElement Wire(IActionResult result) =>
        JsonSerializer.SerializeToElement(((ObjectResult)result).Value, Web);

    private static void AssertKeptState(JsonElement item)
    {
        Assert.Equal("semi-skimmed", item.GetProperty("note").GetString());
        Assert.True(item.GetProperty("isStruck").GetBoolean());
        Assert.True(item.GetProperty("isPurchased").GetBoolean());
        Assert.Equal(Checked, item.GetProperty("checkedAt").GetDateTimeOffset());
    }

    private async Task<JsonElement> Listed() =>
        Assert.Single(Wire(await _items.GetItems(_householdId, DeviceId)).EnumerateArray());

    [Fact]
    public async Task UpdateItem_ThenGetItems_KeepsNoteStrikeThroughAndCheckedAt()
    {
        var id = Guid.NewGuid();
        await _items.AddItem(_householdId, new AddItemRequest { DeviceId = DeviceId, Id = id, Name = "Milk", CategoryId = Dairy });

        var updated = await _items.UpdateItem(_householdId, id, new UpdateItemRequest
        {
            DeviceId = DeviceId, Name = "Milk", CategoryId = Dairy,
            Note = "semi-skimmed", IsStruck = true, IsPurchased = true, CheckedAt = Checked,
        });

        AssertKeptState(Wire(updated));
        AssertKeptState(await Listed());
    }

    [Fact]
    public async Task AddItem_KeepsNoteStrikeThroughAndCheckedAt()
    {
        // An Item re-added after an undone Delete, or added with a note, arrives with its state.
        var body = JsonSerializer.Serialize(new
        {
            deviceId = DeviceId, id = Guid.NewGuid(), name = "Milk", categoryId = Dairy, source = "Manual",
            note = "semi-skimmed", isStruck = true, isPurchased = true, checkedAt = Checked,
        });

        var added = await _items.AddItem(_householdId, JsonSerializer.Deserialize<AddItemRequest>(body, Web)!);

        AssertKeptState(Wire(added));
        AssertKeptState(await Listed());
    }

    /// <summary>The seed Item as the app sends it when a list is first shared.</summary>
    internal static ShoppingItemDto SeedDto() => JsonSerializer.Deserialize<ShoppingItemDto>(JsonSerializer.Serialize(new
    {
        id = Guid.NewGuid(), name = "Milk", categoryId = Dairy, categoryName = "Dairy", source = "Manual",
        note = "semi-skimmed", isStruck = true, isPurchased = true, checkedAt = Checked,
        createdAt = Checked, updatedAt = Checked,
    }), Web)!;

    [Fact]
    public async Task SeedingAShare_KeepsNoteStrikeThroughAndCheckedAt()
    {
        await _factory.SeedAsync(_householdId, [SeedDto()], []);

        AssertKeptState(await Listed());
    }

    [Fact]
    public async Task RedeemInvite_ReturnsNoteStrikeThroughAndCheckedAt()
    {
        await _factory.SeedAsync(_householdId, [], []);
        await _factory.CreateShoppingListRepository(_householdId).AddWithIdAsync(new ShoppingItem
        {
            Id = Guid.NewGuid(), Name = "Milk", CategoryId = Dairy,
            Note = "semi-skimmed", IsStruck = true, IsPurchased = true, CheckedAt = Checked,
        });
        var invites = new Mock<IInviteRepository>();
        invites.Setup(i => i.RedeemAndCreateMembershipAsync("12345", "device-2"))
            .ReturnsAsync(new InviteRedemptionResult(InviteRedemptionOutcome.Success, new Invite { HouseholdId = _householdId }));
        _memberships.Setup(m => m.GetAllForHouseholdAsync(_householdId)).ReturnsAsync([]);
        var households = new HouseholdsController(_households.Object, _memberships.Object, invites.Object, _factory,
            TestDevices.AllowAll().Object, TestDevices.Limiter());

        var result = await households.RedeemInvite("12345", new RedeemInviteRequest { DeviceId = "device-2" });

        AssertKeptState(Assert.Single(Wire(result).GetProperty("items").EnumerateArray()));
    }
}

/// <summary>#127, the production storage: seeding a shared list keeps each Item's state.</summary>
public class DynamoDbSharedItemSeedTests : IClassFixture<DynamoDbTestFixture>
{
    private readonly DynamoDbTestFixture _fixture;

    public DynamoDbSharedItemSeedTests(DynamoDbTestFixture fixture) => _fixture = fixture;

    [Fact]
    public async Task SeedAsync_KeepsNoteStrikeThroughAndCheckedAt()
    {
        var factory = new DynamoDbHouseholdShoppingDataFactory(_fixture.Provider);
        var householdId = Guid.NewGuid();
        var seed = SharedItemStateRoundTripTests.SeedDto();

        await factory.SeedAsync(householdId, [seed], []);

        var item = Assert.Single(await factory.CreateShoppingListRepository(householdId).GetAllAsync());
        Assert.Equal("semi-skimmed", item.Note);
        Assert.True(item.IsStruck);
        Assert.Equal(DateTimeOffset.Parse("2026-12-20T09:30:00Z"), item.CheckedAt);
    }
}
