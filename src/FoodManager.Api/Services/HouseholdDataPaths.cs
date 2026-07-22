namespace FoodManager.Api.Services;

/// <summary>Resolves the per-household data directory
/// (<c>Data/households/{householdId}/</c>, research.md §4) that
/// <see cref="JsonShoppingListRepository"/>/<see cref="JsonCategoryRepository"/> are constructed
/// against once a list is shared. The pre-existing global registration in Program.cs (used by
/// AlexaController/GoogleController) is unaffected — it keeps constructing these against the
/// fixed <c>Data/</c> directory directly.</summary>
public static class HouseholdDataPaths
{
    public static string DirectoryFor(string dataDir, Guid householdId) =>
        Path.Combine(dataDir, "households", householdId.ToString());
}
