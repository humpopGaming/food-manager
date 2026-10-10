using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public enum AddSignInMethodOutcome
{
    /// <summary>The method was new and is now attached to the account.</summary>
    Added,

    /// <summary>The same method is already on this very account — nothing changed.</summary>
    AlreadyOnThisAccount,

    /// <summary>The method already belongs to a different account — nothing changed.</summary>
    BelongsToOther,
}

public readonly record struct AddSignInMethodResult(AddSignInMethodOutcome Outcome, Guid? OtherAccountId = null);

/// <summary>Storage for <see cref="SignInMethod"/> rows (spec 030, data-model.md). Unique on
/// <c>(Provider, Subject)</c>: one method maps to at most one account, enforced by the store
/// (a conditional write / unique index), never by a read-then-write.</summary>
public interface ISignInMethodRepository
{
    Task<SignInMethod?> FindAsync(string provider, string subject);

    /// <summary>All methods of the account, oldest first.</summary>
    Task<IReadOnlyList<SignInMethod>> ListForAccountAsync(Guid userAccountId);

    /// <summary>Atomically attaches <paramref name="method"/> if no account holds
    /// <c>(Provider, Subject)</c> yet. Never moves a method between accounts.</summary>
    Task<AddSignInMethodResult> TryAddAsync(SignInMethod method);

    /// <summary>Removes one method of the account. False when the id is unknown or belongs to another account.</summary>
    Task<bool> DeleteAsync(Guid userAccountId, Guid methodId);

    /// <summary>Removes every method of the account (account deletion, FR-020). Idempotent.</summary>
    Task DeleteAllForAccountAsync(Guid userAccountId);

    /// <summary>Re-points every method of <paramref name="fromAccountId"/> to <paramref name="toAccountId"/>
    /// (account merge). Idempotent, so a retry after a partial failure completes.</summary>
    Task ReassignAsync(Guid fromAccountId, Guid toAccountId);
}
