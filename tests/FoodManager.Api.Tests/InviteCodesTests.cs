using FoodManager.Api.Services;
using Xunit;

namespace FoodManager.Api.Tests;

public class InviteCodesTests
{
    [Fact]
    public void Next_IsAlwaysFiveDigits_AndVaries()
    {
        var codes = Enumerable.Range(0, 500).Select(_ => InviteCodes.Next()).ToList();

        Assert.All(codes, c => Assert.Matches("^[0-9]{5}$", c));
        Assert.True(codes.Distinct().Count() > 400);
    }
}
