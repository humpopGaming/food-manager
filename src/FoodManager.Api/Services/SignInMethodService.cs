using FoodManager.Shared.Models;

namespace FoodManager.Api.Services;

public sealed record SignInMethodDto(string Id, string Provider, string? Email, DateTimeOffset AddedAt);

public sealed record SignInAccountDto(string? Email, string? Name, IReadOnlyList<SignInMethodDto> Methods);

/// <summary>Common success body of every sign-in (contracts/auth-api.md).</summary>
public sealed record SignInResponse(string SessionToken, SignInAccountDto Account, bool Created);

/// <summary>Reads an account's sign-in methods for display, including the lazy migration step: an
/// account created before spec 030 that only has the legacy <c>GoogleSubject</c> gets its
/// <c>google</c> method row written the first time its methods are listed (data-model.md §Migration).</summary>
public sealed class SignInMethodService
{
    private readonly ISignInMethodRepository _methods;

    public SignInMethodService(ISignInMethodRepository methods)
    {
        _methods = methods;
    }

    public async Task<IReadOnlyList<SignInMethod>> ListAsync(UserAccount account)
    {
        var methods = await _methods.ListForAccountAsync(account.Id);
        if (!string.IsNullOrEmpty(account.GoogleSubject)
            && !methods.Any(m => m.Provider == SignInProviders.Google && m.Subject == account.GoogleSubject))
        {
            var result = await _methods.TryAddAsync(new SignInMethod
            {
                Id = Guid.NewGuid(),
                Provider = SignInProviders.Google,
                Subject = account.GoogleSubject,
                UserAccountId = account.Id,
                Email = string.IsNullOrEmpty(account.Email) ? null : account.Email,
                AddedAt = DateTimeOffset.UtcNow,
            });
            if (result.Outcome == AddSignInMethodOutcome.Added)
                methods = await _methods.ListForAccountAsync(account.Id);
        }
        return methods;
    }

    public static SignInMethodDto ToDto(SignInMethod m) => new(m.Id.ToString("N"), m.Provider, m.Email, m.AddedAt);

    public async Task<SignInResponse> BuildResponseAsync(UserAccount account, string sessionToken, bool created)
    {
        var methods = await ListAsync(account);
        return new SignInResponse(
            sessionToken,
            new SignInAccountDto(
                string.IsNullOrEmpty(account.Email) ? null : account.Email,
                string.IsNullOrEmpty(account.Name) ? null : account.Name,
                methods.Select(ToDto).ToList()),
            created);
    }
}
