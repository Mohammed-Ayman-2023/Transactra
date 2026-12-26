using System.Text.Json;
using Microsoft.Extensions.Caching.Memory;
using MySqlConnector;

namespace Transactra.Web.Platform;

/// <summary>Reads and writes the organizations registry in the platform database. Host lookups are cached briefly.</summary>
public sealed class OrganizationStore(PlatformDb db, IMemoryCache cache)
{
    private const string Columns =
        "orgId, slug, name, dbName, status, plan, currency, accentColor, ownerEmail, customDomain, hasTrainingData, schemaVersion, createdAt";
    private static readonly TimeSpan CacheFor = TimeSpan.FromSeconds(30);

    private static Organization Map(MySqlDataReader r) => new(
        r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4), r.GetString(5), r.GetString(6),
        r.GetString(7), r.GetString(8), r.IsDBNull(9) ? null : r.GetString(9), r.GetBoolean(10),
        r.IsDBNull(11) ? null : r.GetString(11), r.GetDateTime(12));

    private async Task<List<Organization>> QueryAsync(string where, params MySqlParameter[] parameters)
    {
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand($"SELECT {Columns} FROM organizations {where}", connection);
        command.Parameters.AddRange(parameters);
        await using var reader = await command.ExecuteReaderAsync();
        var list = new List<Organization>();
        while (await reader.ReadAsync()) list.Add(Map(reader));
        return list;
    }

    public async Task<Organization?> FindBySlugAsync(string slug) =>
        (await QueryAsync("WHERE slug = @s", new MySqlParameter("@s", slug))).FirstOrDefault();

    public async Task<Organization?> FindByIdAsync(int id) =>
        (await QueryAsync("WHERE orgId = @id", new MySqlParameter("@id", id))).FirstOrDefault();

    public Task<List<Organization>> ListAsync() => QueryAsync("ORDER BY createdAt DESC");

    /// <summary>Resolves a request host: a subdomain of the root domain or an organization's custom domain.</summary>
    public async Task<Organization?> FindByHostAsync(string? slug, string host)
    {
        var key = $"org-host:{slug}:{host}";
        if (cache.TryGetValue(key, out Organization? cached)) return cached;
        var org = slug is not null
            ? await FindBySlugAsync(slug)
            : (await QueryAsync("WHERE customDomain = @d", new MySqlParameter("@d", host))).FirstOrDefault();
        cache.Set(key, org, CacheFor);
        return org;
    }

    /// <summary>Host lookups are cached for 30 seconds; any change to an organization clears them at once.</summary>
    private void ClearHostCache()
    {
        if (cache is MemoryCache memory) memory.Compact(1.0);
    }

    public async Task<Organization> CreateAsync(string slug, string name, string currency, string accentColor, string ownerEmail)
    {
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand(
            """
            INSERT INTO organizations(slug, name, dbName, status, currency, accentColor, ownerEmail)
            VALUES (@slug, @name, @db, 'Provisioning', @currency, @accent, @owner)
            """, connection);
        command.Parameters.AddWithValue("@slug", slug);
        command.Parameters.AddWithValue("@name", name);
        command.Parameters.AddWithValue("@db", Slugs.DatabaseFor(slug));
        command.Parameters.AddWithValue("@currency", currency);
        command.Parameters.AddWithValue("@accent", accentColor);
        command.Parameters.AddWithValue("@owner", ownerEmail);
        await command.ExecuteNonQueryAsync();
        return (await FindBySlugAsync(slug))!;
    }

    public async Task<bool> SlugTakenAsync(string slug) => await FindBySlugAsync(slug) is not null;

    public async Task UpdateAsync(int orgId, string? status = null, bool? hasTrainingData = null, string? schemaVersion = null,
        string? name = null, string? accentColor = null, string? customDomain = null, bool clearCustomDomain = false, string? plan = null)
    {
        var sets = new List<string>();
        var parameters = new List<MySqlParameter> { new("@id", orgId) };
        void Add(string column, object value) { sets.Add($"{column} = @{column}"); parameters.Add(new($"@{column}", value)); }
        if (status is not null) Add("status", status);
        if (hasTrainingData is not null) Add("hasTrainingData", hasTrainingData.Value);
        if (schemaVersion is not null) Add("schemaVersion", schemaVersion);
        if (name is not null) Add("name", name);
        if (accentColor is not null) Add("accentColor", accentColor);
        if (plan is not null) Add("plan", plan);
        if (customDomain is not null) Add("customDomain", customDomain);
        if (clearCustomDomain) sets.Add("customDomain = NULL");
        if (sets.Count == 0) return;
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand($"UPDATE organizations SET {string.Join(", ", sets)} WHERE orgId = @id", connection);
        command.Parameters.AddRange(parameters.ToArray());
        await command.ExecuteNonQueryAsync();
        ClearHostCache();
    }

    public async Task DeleteAsync(int orgId)
    {
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand("DELETE FROM organizations WHERE orgId = @id", connection);
        command.Parameters.AddWithValue("@id", orgId);
        await command.ExecuteNonQueryAsync();
        ClearHostCache();
    }

    public async Task LogEventAsync(int? orgId, string? actor, string action, string outcome = "Success", object? details = null)
    {
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand(
            "INSERT INTO platform_events(orgId, actor, action, outcome, details) VALUES (@o, @a, @x, @r, @d)", connection);
        command.Parameters.AddWithValue("@o", (object?)orgId ?? DBNull.Value);
        command.Parameters.AddWithValue("@a", (object?)actor ?? DBNull.Value);
        command.Parameters.AddWithValue("@x", action);
        command.Parameters.AddWithValue("@r", outcome);
        command.Parameters.AddWithValue("@d", details is null ? DBNull.Value : JsonSerializer.Serialize(details));
        await command.ExecuteNonQueryAsync();
    }

    public async Task<List<PlatformEvent>> RecentEventsAsync(int? orgId, int take = 50)
    {
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand(
            $"""
            SELECT e.occurredAt, o.slug, e.actor, e.action, e.outcome, CAST(e.details AS CHAR)
            FROM platform_events e LEFT JOIN organizations o ON o.orgId = e.orgId
            {(orgId is null ? "" : "WHERE e.orgId = @o")}
            ORDER BY e.eventId DESC LIMIT {take}
            """, connection);
        if (orgId is not null) command.Parameters.AddWithValue("@o", orgId);
        await using var reader = await command.ExecuteReaderAsync();
        var list = new List<PlatformEvent>();
        while (await reader.ReadAsync())
            list.Add(new(reader.GetDateTime(0), reader.IsDBNull(1) ? null : reader.GetString(1), reader.IsDBNull(2) ? null : reader.GetString(2),
                reader.GetString(3), reader.GetString(4), reader.IsDBNull(5) ? null : reader.GetString(5)));
        return list;
    }

    public async Task<Dictionary<int, OrgStats>> StatsAsync(IEnumerable<Organization> orgs)
    {
        var result = new Dictionary<int, OrgStats>();
        await using var connection = await db.OpenAdminAsync();
        foreach (var org in orgs.Where(o => o.Status is OrganizationStatus.Active or OrganizationStatus.Suspended))
        {
            try
            {
                await using var command = new MySqlCommand(
                    $"SELECT (SELECT COUNT(*) FROM `{org.DbName}`.users), (SELECT COUNT(*) FROM `{org.DbName}`.accounts), (SELECT COUNT(*) FROM `{org.DbName}`.transfers)",
                    connection);
                await using var reader = await command.ExecuteReaderAsync();
                if (await reader.ReadAsync()) result[org.OrgId] = new(reader.GetInt64(0), reader.GetInt64(1), reader.GetInt64(2));
            }
            catch (MySqlException) { /* database missing or mid-reset: show no numbers */ }
        }
        return result;
    }
}

public sealed record PlatformEvent(DateTime OccurredAt, string? OrgSlug, string? Actor, string Action, string Outcome, string? Details);
public sealed record OrgStats(long Users, long Accounts, long Transfers);
