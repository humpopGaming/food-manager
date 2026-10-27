using System.Text.Json;
using FoodManager.Shared.Models;
using SQLite;

namespace FoodManager.Api.Services;

/// <summary>SQLite-backed <see cref="IRecipeRepository"/> for the Local storage backend. Each recipe
/// is stored as its JSON document; the rows only add the keys and ordering.</summary>
public class SqliteRecipeRepository : IRecipeRepository
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly SQLiteAsyncConnection _db;
    private bool _initialised;

    public SqliteRecipeRepository(string dbPath)
    {
        _db = new SQLiteAsyncConnection(dbPath);
    }

    public class IndexedRecipeRow
    {
        [PrimaryKey]
        public string Id { get; set; } = string.Empty;
        public string Json { get; set; } = string.Empty;
    }

    public class OwnRecipeRow
    {
        [PrimaryKey, AutoIncrement]
        public int RowId { get; set; }

        [Indexed(Name = "IX_OwnRecipeRow_Account_Recipe", Unique = true, Order = 1)]
        public Guid AccountId { get; set; }

        [Indexed(Name = "IX_OwnRecipeRow_Account_Recipe", Unique = true, Order = 2)]
        public string RecipeId { get; set; } = string.Empty;

        public long SavedAt { get; set; }
        public string Json { get; set; } = string.Empty;
    }

    public class FavouriteRecipeRow
    {
        [PrimaryKey, AutoIncrement]
        public int RowId { get; set; }

        [Indexed(Name = "IX_FavouriteRecipeRow_Account_Recipe", Unique = true, Order = 1)]
        public Guid AccountId { get; set; }

        [Indexed(Name = "IX_FavouriteRecipeRow_Account_Recipe", Unique = true, Order = 2)]
        public string RecipeId { get; set; } = string.Empty;

        public long FavouritedAt { get; set; }
        public string Json { get; set; } = string.Empty;
    }

    public async Task<RecipeSearchResult> SearchIndexAsync(RecipeSearch search)
    {
        await EnsureInitialisedAsync();
        var rows = await _db.Table<IndexedRecipeRow>().ToListAsync();
        return RecipeSearchRules.Page(rows.Select(r => Read(r.Json)), search);
    }

    public async Task<Recipe?> GetIndexedAsync(string id)
    {
        await EnsureInitialisedAsync();
        var row = await _db.Table<IndexedRecipeRow>().Where(r => r.Id == id).FirstOrDefaultAsync();
        return row is null ? null : Read(row.Json);
    }

    public async Task UpsertIndexedAsync(Recipe recipe)
    {
        await EnsureInitialisedAsync();
        await _db.InsertOrReplaceAsync(new IndexedRecipeRow { Id = recipe.Id, Json = Write(recipe) });
    }

    public async Task<IReadOnlyList<Recipe>> ListOwnAsync(Guid accountId)
    {
        await EnsureInitialisedAsync();
        var rows = await _db.Table<OwnRecipeRow>().Where(r => r.AccountId == accountId).ToListAsync();
        return rows.OrderByDescending(r => r.SavedAt).ThenBy(r => r.RecipeId, StringComparer.Ordinal)
            .Select(r => Read(r.Json)).ToList();
    }

    public async Task SaveOwnAsync(Guid accountId, Recipe recipe)
    {
        await EnsureInitialisedAsync();
        var json = Write(recipe);
        await _db.RunInTransactionAsync(conn =>
        {
            var existing = conn.Table<OwnRecipeRow>()
                .Where(r => r.AccountId == accountId && r.RecipeId == recipe.Id).FirstOrDefault();
            if (existing is null)
                conn.Insert(new OwnRecipeRow
                {
                    AccountId = accountId, RecipeId = recipe.Id, SavedAt = DateTime.UtcNow.Ticks, Json = json,
                });
            else
                conn.Execute("UPDATE OwnRecipeRow SET Json = ? WHERE RowId = ?", json, existing.RowId);
            // A favourite keeps a copy of the facts, so an edit has to reach it too.
            conn.Execute(
                "UPDATE FavouriteRecipeRow SET Json = ? WHERE AccountId = ? AND RecipeId = ?",
                json, accountId, recipe.Id);
        });
    }

    public async Task<bool> DeleteOwnAsync(Guid accountId, string recipeId)
    {
        await EnsureInitialisedAsync();
        var removed = 0;
        await _db.RunInTransactionAsync(conn =>
        {
            removed = conn.Execute("DELETE FROM OwnRecipeRow WHERE AccountId = ? AND RecipeId = ?", accountId, recipeId);
            if (removed > 0)
                conn.Execute("DELETE FROM FavouriteRecipeRow WHERE AccountId = ? AND RecipeId = ?", accountId, recipeId);
        });
        return removed > 0;
    }

    public async Task<IReadOnlyList<Recipe>> ListFavouritesAsync(Guid accountId)
    {
        await EnsureInitialisedAsync();
        var rows = await _db.Table<FavouriteRecipeRow>().Where(r => r.AccountId == accountId).ToListAsync();
        return rows.OrderByDescending(r => r.FavouritedAt).ThenBy(r => r.RecipeId, StringComparer.Ordinal)
            .Select(r => Read(r.Json)).ToList();
    }

    public async Task SetFavouriteAsync(Guid accountId, Recipe recipe, bool favourite)
    {
        await EnsureInitialisedAsync();
        var json = Write(recipe);
        await _db.RunInTransactionAsync(conn =>
        {
            conn.Execute("DELETE FROM FavouriteRecipeRow WHERE AccountId = ? AND RecipeId = ?", accountId, recipe.Id);
            if (favourite)
                conn.Insert(new FavouriteRecipeRow
                {
                    AccountId = accountId, RecipeId = recipe.Id, FavouritedAt = DateTime.UtcNow.Ticks, Json = json,
                });
        });
    }

    public async Task DeleteAllForAccountAsync(Guid accountId)
    {
        await EnsureInitialisedAsync();
        await _db.RunInTransactionAsync(conn =>
        {
            conn.Execute("DELETE FROM OwnRecipeRow WHERE AccountId = ?", accountId);
            conn.Execute("DELETE FROM FavouriteRecipeRow WHERE AccountId = ?", accountId);
        });
    }

    public async Task ReassignAccountAsync(Guid fromAccountId, Guid toAccountId)
    {
        await EnsureInitialisedAsync();
        if (fromAccountId == toAccountId) return;
        await _db.RunInTransactionAsync(conn =>
        {
            foreach (var table in new[] { "OwnRecipeRow", "FavouriteRecipeRow" })
            {
                // The target's copy wins where both hold the same recipe id.
                conn.Execute(
                    $"DELETE FROM {table} WHERE AccountId = ? AND RecipeId IN (SELECT RecipeId FROM {table} WHERE AccountId = ?)",
                    fromAccountId, toAccountId);
                conn.Execute($"UPDATE {table} SET AccountId = ? WHERE AccountId = ?", toAccountId, fromAccountId);
            }
        });
    }

    internal static string Write(Recipe recipe) => JsonSerializer.Serialize(recipe, Json);

    internal static Recipe Read(string json) => JsonSerializer.Deserialize<Recipe>(json, Json) ?? new Recipe();

    private async Task EnsureInitialisedAsync()
    {
        if (_initialised) return;
        await _db.CreateTableAsync<IndexedRecipeRow>();
        await _db.CreateTableAsync<OwnRecipeRow>();
        await _db.CreateTableAsync<FavouriteRecipeRow>();
        _initialised = true;
    }
}
