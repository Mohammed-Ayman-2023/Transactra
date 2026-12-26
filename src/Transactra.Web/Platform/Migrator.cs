using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.Identity;
using Microsoft.Extensions.Options;
using MySqlConnector;

namespace Transactra.Web.Platform;

/// <summary>
/// Builds and upgrades databases from the scripts in sql/mysql:
/// <list type="bullet">
/// <item><c>platform/V*.sql</c>: the platform database, applied once each.</item>
/// <item><c>tenant/V*.sql</c>: an organization's tables, applied once each, in order.</item>
/// <item><c>tenant/R__*.sql</c>: routines, views and reference data, re-applied whenever their content changes.</item>
/// <item><c>training/*.sql</c>: the optional training dataset, loaded only into a fresh organization database.</item>
/// </list>
/// Applied scripts are recorded in a schema_migrations table in each database with their SHA-256 checksum.
/// </summary>
public sealed class Migrator(PlatformDb db, OrganizationStore organizations, IOptions<PlatformOptions> options,
    IPasswordHasher<object> hasher, ILogger<Migrator> logger)
{
    private static readonly object Subject = new();
    private readonly string scripts = options.Value.ResolveScriptsPath();
    private readonly PlatformOptions settings = options.Value;

    private static string Checksum(string text) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(text.Replace("\r\n", "\n"))));

    private IEnumerable<string> Files(string folder, string pattern) =>
        Directory.Exists(Path.Combine(scripts, folder))
            ? Directory.GetFiles(Path.Combine(scripts, folder), pattern).OrderBy(f => Path.GetFileName(f), StringComparer.Ordinal)
            : throw new DirectoryNotFoundException($"SQL scripts not found at {Path.Combine(scripts, folder)}. Set Platform:ScriptsPath.");

    public static async Task ExecuteScriptAsync(MySqlConnection connection, string script, int timeoutSeconds = 300)
    {
        foreach (var statement in SqlScript.Split(script))
        {
            await using var command = new MySqlCommand(statement, connection) { CommandTimeout = timeoutSeconds };
            await command.ExecuteNonQueryAsync();
        }
    }

    private static async Task EnsureMigrationTableAsync(MySqlConnection connection)
    {
        await using var command = new MySqlCommand(
            """
            CREATE TABLE IF NOT EXISTS schema_migrations (
                script VARCHAR(100) NOT NULL PRIMARY KEY,
                checksum CHAR(64) NOT NULL,
                appliedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
            ) ENGINE=InnoDB
            """, connection);
        await command.ExecuteNonQueryAsync();
    }

    private static async Task<Dictionary<string, string>> AppliedAsync(MySqlConnection connection)
    {
        var applied = new Dictionary<string, string>(StringComparer.Ordinal);
        await using var command = new MySqlCommand("SELECT script, checksum FROM schema_migrations", connection);
        await using var reader = await command.ExecuteReaderAsync();
        while (await reader.ReadAsync()) applied[reader.GetString(0)] = reader.GetString(1);
        return applied;
    }

    private static async Task RecordAsync(MySqlConnection connection, string script, string checksum)
    {
        await using var command = new MySqlCommand(
            "INSERT INTO schema_migrations(script, checksum) VALUES (@s, @c) ON DUPLICATE KEY UPDATE checksum = @c, appliedAt = NOW()", connection);
        command.Parameters.AddWithValue("@s", script);
        command.Parameters.AddWithValue("@c", checksum);
        await command.ExecuteNonQueryAsync();
    }

    /// <summary>Applies versioned scripts once and repeatable scripts when they change. Returns the latest version applied.</summary>
    private async Task<string?> ApplyFolderAsync(MySqlConnection connection, string folder, bool repeatables)
    {
        await EnsureMigrationTableAsync(connection);
        var applied = await AppliedAsync(connection);
        string? latest = null;
        foreach (var file in Files(folder, "V*.sql"))
        {
            var name = $"{folder}/{Path.GetFileName(file)}";
            latest = Path.GetFileName(file).Split("__")[0];
            if (applied.ContainsKey(name)) continue;
            var text = await File.ReadAllTextAsync(file);
            logger.LogInformation("Applying {Script} to {Database}", name, connection.Database);
            await ExecuteScriptAsync(connection, text);
            await RecordAsync(connection, name, Checksum(text));
        }
        if (repeatables)
        {
            foreach (var file in Files(folder, "R__*.sql"))
            {
                var name = $"{folder}/{Path.GetFileName(file)}";
                var text = await File.ReadAllTextAsync(file);
                var sum = Checksum(text);
                if (applied.TryGetValue(name, out var existing) && existing == sum) continue;
                logger.LogInformation("Applying {Script} to {Database}", name, connection.Database);
                await ExecuteScriptAsync(connection, text);
                await RecordAsync(connection, name, sum);
            }
        }
        return latest;
    }

    // ---------------- Platform database ----------------

    public async Task EnsurePlatformAsync()
    {
        await using (var server = await db.OpenAdminAsync())
        await using (var create = new MySqlCommand(
            $"CREATE DATABASE IF NOT EXISTS `{db.PlatformDatabase}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci", server))
            await create.ExecuteNonQueryAsync();
        await using var connection = await db.OpenPlatformAsync();
        await ApplyFolderAsync(connection, "platform", repeatables: false);
    }

    public async Task EnsureBootstrapAdminAsync()
    {
        if (string.IsNullOrWhiteSpace(settings.BootstrapAdminEmail) || string.IsNullOrWhiteSpace(settings.BootstrapAdminPassword)) return;
        await using var connection = await db.OpenPlatformAsync();
        await using var count = new MySqlCommand("SELECT COUNT(*) FROM platform_admins", connection);
        if (Convert.ToInt32(await count.ExecuteScalarAsync()) > 0) return;
        await using var insert = new MySqlCommand(
            "INSERT INTO platform_admins(email, displayName, passwordHash) VALUES (@e, 'Platform administrator', @h)", connection);
        insert.Parameters.AddWithValue("@e", settings.BootstrapAdminEmail.Trim().ToLowerInvariant());
        insert.Parameters.AddWithValue("@h", hasher.HashPassword(Subject, settings.BootstrapAdminPassword));
        await insert.ExecuteNonQueryAsync();
        logger.LogInformation("Created the first platform administrator {Email}", settings.BootstrapAdminEmail);
    }

    // ---------------- Organization databases ----------------

    private static string EscapeGrantName(string name) => name.Replace("_", "\\_");

    private async Task EnsureDatabaseAndLoginAsync(Organization org)
    {
        await using var server = await db.OpenAdminAsync();
        var user = db.TenantUser(org);
        var host = settings.TenantUserHost;
        var statements = new[]
        {
            $"CREATE DATABASE IF NOT EXISTS `{org.DbName}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci",
            $"CREATE USER IF NOT EXISTS '{user}'@'{host}' IDENTIFIED BY @password",
            $"ALTER USER '{user}'@'{host}' IDENTIFIED BY @password",
            // Read and run procedures in its own database only. Procedures run with their definer's rights.
            $"GRANT SELECT, EXECUTE ON `{EscapeGrantName(org.DbName)}`.* TO '{user}'@'{host}'"
        };
        foreach (var sql in statements)
        {
            await using var command = new MySqlCommand(sql, server);
            if (sql.Contains("@password")) command.Parameters.AddWithValue("@password", db.TenantPassword(org));
            await command.ExecuteNonQueryAsync();
        }
    }

    /// <summary>Brings one organization's database to the latest schema and routines.</summary>
    public async Task<string?> MigrateOrganizationAsync(Organization org)
    {
        await EnsureDatabaseAndLoginAsync(org);
        await using var connection = await db.OpenAdminAsync(org.DbName);
        var version = await ApplyFolderAsync(connection, "tenant", repeatables: true);
        await SetCurrencyAsync(connection, org.Currency);
        if (version is not null && version != org.SchemaVersion) await organizations.UpdateAsync(org.OrgId, schemaVersion: version);
        return version;
    }

    private static async Task SetCurrencyAsync(MySqlConnection connection, string currency)
    {
        // Column defaults decide the currency of every new account and transfer in this organization.
        foreach (var sql in new[]
                 {
                     $"ALTER TABLE accounts ALTER COLUMN currency SET DEFAULT '{currency}'",
                     $"ALTER TABLE transfers ALTER COLUMN currency SET DEFAULT '{currency}'",
                     $"UPDATE accounts SET currency = '{currency}' WHERE isInternal AND currency <> '{currency}' AND NOT EXISTS (SELECT 1 FROM transfers LIMIT 1)"
                 })
        {
            await using var command = new MySqlCommand(sql, connection);
            await command.ExecuteNonQueryAsync();
        }
    }

    /// <summary>Loads the training dataset into a fresh database and makes every seeded login unusable by password.</summary>
    private async Task LoadTrainingDataAsync(Organization org)
    {
        await using var connection = await db.OpenAdminAsync(org.DbName);
        await using (var check = new MySqlCommand("SELECT COUNT(*) FROM users", connection))
            if (Convert.ToInt32(await check.ExecuteScalarAsync()) > 0)
                throw new InvalidOperationException("Training data can only be loaded into an empty organization database.");
        foreach (var file in Files("training", "*.sql"))
            await ExecuteScriptAsync(connection, await File.ReadAllTextAsync(file));
        // Nobody knows this password: personas are reached only through the audited "Practice as" screen.
        var unusable = hasher.HashPassword(Subject, Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)));
        await using var scramble = new MySqlCommand("UPDATE users SET passwordHash = @h, mustChangePassword = FALSE", connection);
        scramble.Parameters.AddWithValue("@h", unusable);
        await scramble.ExecuteNonQueryAsync();
    }

    private static async Task<int> CreateAdministratorAsync(MySqlConnection connection, string email, string displayName, string passwordHash)
    {
        await using var insert = new MySqlCommand(
            "INSERT INTO users(email, displayName, passwordHash, status) VALUES (@e, @n, @h, 'Active')", connection);
        insert.Parameters.AddWithValue("@e", email.Trim().ToLowerInvariant());
        insert.Parameters.AddWithValue("@n", displayName.Trim());
        insert.Parameters.AddWithValue("@h", passwordHash);
        await insert.ExecuteNonQueryAsync();
        var userId = (int)insert.LastInsertedId;
        await using var role = new MySqlCommand("INSERT INTO user_roles(userId, roleId, assignedBy) VALUES (@u, 4, NULL)", connection);
        role.Parameters.AddWithValue("@u", userId);
        await role.ExecuteNonQueryAsync();
        await using var audit = new MySqlCommand(
            "CALL usp_WriteAudit(@u, 'OrganizationOwnerCreated', 'User', CAST(@u AS CHAR), 'Success', NULL)", connection);
        audit.Parameters.AddWithValue("@u", userId);
        await audit.ExecuteNonQueryAsync();
        return userId;
    }

    /// <summary>Creates an organization's database, login, schema, optional training data and first administrator.</summary>
    public async Task ProvisionAsync(Organization org, string ownerEmail, string ownerName, string ownerPasswordHash, bool trainingData)
    {
        try
        {
            await MigrateOrganizationAsync(org);
            if (trainingData) await LoadTrainingDataAsync(org);
            await using (var connection = await db.OpenAdminAsync(org.DbName))
                await CreateAdministratorAsync(connection, ownerEmail, ownerName, ownerPasswordHash);
            await organizations.UpdateAsync(org.OrgId, status: OrganizationStatus.Active, hasTrainingData: trainingData);
            await organizations.LogEventAsync(org.OrgId, ownerEmail, "OrganizationProvisioned", details: new { trainingData });
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "Provisioning {Slug} failed", org.Slug);
            await organizations.UpdateAsync(org.OrgId, status: OrganizationStatus.Failed);
            await organizations.LogEventAsync(org.OrgId, ownerEmail, "OrganizationProvisioned", "Failed", new { error = ex.Message });
            throw;
        }
    }

    /// <summary>Deletes all of an organization's banking data and rebuilds it, keeping the administrator who asked.</summary>
    public async Task<int> ResetAsync(Organization org, int keepUserId, bool trainingData, string actor)
    {
        string email, name, hash;
        await using (var connection = await db.OpenAdminAsync(org.DbName))
        await using (var read = new MySqlCommand("SELECT email, displayName, passwordHash FROM users WHERE userId = @u", connection))
        {
            read.Parameters.AddWithValue("@u", keepUserId);
            await using var reader = await read.ExecuteReaderAsync();
            if (!await reader.ReadAsync()) throw new InvalidOperationException("The administrator to keep was not found.");
            (email, name, hash) = (reader.GetString(0), reader.GetString(1), reader.GetString(2));
        }
        await DropDatabaseAsync(org);
        await MigrateOrganizationAsync(org);
        if (trainingData) await LoadTrainingDataAsync(org);
        int newUserId;
        await using (var connection = await db.OpenAdminAsync(org.DbName))
            newUserId = await CreateAdministratorAsync(connection, email, name, hash);
        await organizations.UpdateAsync(org.OrgId, hasTrainingData: trainingData);
        await organizations.LogEventAsync(org.OrgId, actor, "SandboxReset", details: new { trainingData });
        MySqlConnection.ClearAllPools();
        return newUserId;
    }

    private async Task DropDatabaseAsync(Organization org)
    {
        await using var server = await db.OpenAdminAsync();
        await using var drop = new MySqlCommand($"DROP DATABASE IF EXISTS `{org.DbName}`", server);
        await drop.ExecuteNonQueryAsync();
    }

    /// <summary>Removes an organization completely: database, login and registry entry (platform events are kept).</summary>
    public async Task DeleteOrganizationAsync(Organization org, string actor)
    {
        await DropDatabaseAsync(org);
        await using (var server = await db.OpenAdminAsync())
        await using (var dropUser = new MySqlCommand($"DROP USER IF EXISTS '{db.TenantUser(org)}'@'{settings.TenantUserHost}'", server))
            await dropUser.ExecuteNonQueryAsync();
        await organizations.LogEventAsync(org.OrgId, actor, "OrganizationDeleted", details: new { org.Slug });
        await organizations.DeleteAsync(org.OrgId);
        MySqlConnection.ClearAllPools();
    }

    /// <summary>Upgrades every organization at startup. One failing organization does not stop the others.</summary>
    public async Task MigrateAllAsync()
    {
        foreach (var org in await organizations.ListAsync())
        {
            if (org.Status is not (OrganizationStatus.Active or OrganizationStatus.Suspended)) continue;
            try { await MigrateOrganizationAsync(org); }
            catch (Exception ex) { logger.LogError(ex, "Migrating organization {Slug} failed", org.Slug); }
        }
    }
}
