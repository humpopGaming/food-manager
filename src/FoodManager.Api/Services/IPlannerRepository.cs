namespace FoodManager.Api.Services;

/// <summary>The account's meal planner (#75): one JSON document holding its filters, planned meals,
/// weekly menus and excluded recipes. The server stores it as opaque text; the app owns its shape.</summary>
public sealed record PlannerDocumentRecord(string Json, long Revision, DateTimeOffset UpdatedAt);

/// <summary>A save was made against an out-of-date copy (another device saved first).</summary>
public sealed class PlannerConflictException : Exception
{
    public PlannerConflictException(long currentRevision) : base("The planner changed since it was read.")
    {
        CurrentRevision = currentRevision;
    }

    public long CurrentRevision { get; }
}

public interface IPlannerRepository
{
    Task<PlannerDocumentRecord?> GetAsync(Guid accountId);

    /// <summary>Stores <paramref name="json"/> if the saved revision is still <paramref name="expectedRevision"/>
    /// (0 when nothing is saved yet) and returns the new record (revision + 1). Otherwise throws
    /// <see cref="PlannerConflictException"/> and changes nothing.</summary>
    Task<PlannerDocumentRecord> SaveAsync(Guid accountId, string json, long expectedRevision);

    /// <summary>Removes the account's planner (account deletion). Idempotent.</summary>
    Task DeleteForAccountAsync(Guid accountId);

    /// <summary>Moves the planner of <paramref name="fromAccountId"/> to <paramref name="toAccountId"/> (account
    /// merge) unless the target already has one, which wins. Idempotent.</summary>
    Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId);
}
