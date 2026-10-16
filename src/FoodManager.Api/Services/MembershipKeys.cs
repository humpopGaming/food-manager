using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

/// <summary>The key an account's voice-list membership is stored under (spec 030, research.md R12).
/// Unchanged for every existing account (<c>google:{GoogleSubject}</c>), so no membership row needs
/// to move; accounts created by another provider have no Google subject and use
/// <c>account:{UserAccountId}</c>.</summary>
public static class MembershipKeys
{
    public static string ForAccount(UserAccount account) =>
        string.IsNullOrEmpty(account.GoogleSubject) ? ForAccountId(account.Id) : $"google:{account.GoogleSubject}";

    /// <summary>The key of an account with no Google subject.</summary>
    public static string ForAccountId(Guid userAccountId) => $"account:{userAccountId}";
}
