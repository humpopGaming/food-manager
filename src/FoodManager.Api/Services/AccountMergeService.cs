using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public sealed record MergeResult(IReadOnlyList<SignInMethod> Methods, bool AlexaLinked, Guid? DesignatedHouseholdId);

/// <summary>Folds a <em>source</em> account into the <em>target</em> account after the user proved
/// both (spec 030, research.md R11): the target keeps its identity and everything it already had;
/// the source's sign-in methods, session tokens, Alexa link (only if the target has none) and voice
/// list (only if the target has none) move over, then the source account is deleted. It is called
/// only with a valid merge ticket (<see cref="SignInMethodsController"/>), never on its own.
///
/// <para>Every step is idempotent and the source account is deleted <em>last</em>, so a merge that
/// fails part way is finished by simply running it again. Nothing is matched by email address.</para>
///
/// <para>The legacy <c>GoogleSubject</c> is deliberately <em>not</em> copied: the source's Google
/// method row moves to the target, which is what Google sign-in resolves through; the voice-list
/// membership (keyed by the legacy subject or the account id) is re-keyed to the target's key
/// instead.</para></summary>
public sealed class AccountMergeService
{
    private readonly IUserAccountRepository _accounts;
    private readonly ISignInMethodRepository _methods;
    private readonly IAppSessionTokenRepository _sessions;
    private readonly IAlexaOAuthTokenRepository _alexa;
    private readonly IMembershipRepository _memberships;
    private readonly IRecipeRepository? _recipes;
    private readonly IPlannerRepository? _planner;

    public AccountMergeService(
        IUserAccountRepository accounts,
        ISignInMethodRepository methods,
        IAppSessionTokenRepository sessions,
        IAlexaOAuthTokenRepository alexa,
        IMembershipRepository memberships,
        IRecipeRepository? recipes = null,
        IPlannerRepository? planner = null)
    {
        _accounts = accounts;
        _methods = methods;
        _sessions = sessions;
        _alexa = alexa;
        _memberships = memberships;
        _recipes = recipes;
        _planner = planner;
    }

    public async Task<MergeResult> MergeAsync(Guid targetAccountId, Guid sourceAccountId)
    {
        if (targetAccountId == sourceAccountId)
            throw new ArgumentException("An account cannot be merged into itself.");

        var target = await _accounts.GetByIdAsync(targetAccountId)
            ?? throw new InvalidOperationException("The account to merge into does not exist.");
        var source = await _accounts.GetByIdAsync(sourceAccountId);

        if (source is not null)
        {
            // 1. Sign-in methods and session tokens: both accounts' ways in now reach the target. A
            // source that only holds its Google identity as the legacy GoogleSubject gets that
            // method row written first, or the identity would vanish with the source account.
            await new SignInMethodService(_methods).ListAsync(source);
            await _methods.ReassignAsync(source.Id, target.Id);
            await _sessions.ReassignAccountAsync(source.Id, target.Id);

            // 1b. Own recipes and favourites: the source's move over; the target's copy wins on a clash.
            if (_recipes is not null)
                await _recipes.ReassignAccountAsync(source.Id, target.Id);

            // 1c. Meal planner: the target's own wins; otherwise the source's moves over.
            if (_planner is not null)
                await _planner.ReassignAccountAsync(source.Id, target.Id);

            // 2. Alexa link: the target's own wins; otherwise the source's moves (no re-link needed).
            if (await _alexa.HasActiveTokenAsync(target.Id))
                await _alexa.DeleteAllForAccountAsync(source.Id);
            else
                await _alexa.ReassignAccountAsync(source.Id, target.Id);

            // 3. Voice list: the target's own wins; otherwise the source's moves with its membership.
            await MergeVoiceListAsync(target, source);

            // 4. Display address, only to fill an empty one.
            if (string.IsNullOrEmpty(target.Email) && !string.IsNullOrEmpty(source.Email))
                await _accounts.SetEmailAsync(target.Id, source.Email);

            // 5. Last: the source account itself. Until this succeeds the merge is simply re-run.
            await _accounts.DeleteAsync(source.Id);
        }

        var merged = await _accounts.GetByIdAsync(target.Id) ?? target;
        var methods = await new SignInMethodService(_methods).ListAsync(merged);
        return new MergeResult(methods, await _alexa.HasActiveTokenAsync(target.Id), merged.DesignatedHouseholdId);
    }

    private async Task MergeVoiceListAsync(UserAccount target, UserAccount source)
    {
        if (source.DesignatedHouseholdId is not Guid sourceHousehold) return;

        var sourceKey = MembershipKeys.ForAccount(source);
        var targetKey = MembershipKeys.ForAccount(target);
        var current = (await _accounts.GetByIdAsync(target.Id))?.DesignatedHouseholdId;

        if (current is null || current == sourceHousehold)
        {
            // Idempotent for a retry: setting and re-keying again changes nothing.
            if (current is null) await _accounts.SetDesignatedHouseholdAsync(target.Id, sourceHousehold);
            await _memberships.RekeyAsync(sourceHousehold, sourceKey, targetKey);
        }
        else
        {
            // The target has a voice list of its own: the source's membership is no longer needed.
            await _memberships.DeleteAsync(sourceHousehold, sourceKey);
        }
    }
}
