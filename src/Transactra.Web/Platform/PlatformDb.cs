using System.Security.Cryptography;
using System.Text;
using Microsoft.Extensions.Options;
using MySqlConnector;

namespace Transactra.Web.Platform;

/// <summary>
/// Connections for the platform itself. Two kinds:
/// <list type="bullet">
/// <item>The administrative connection (ConnectionStrings:MySqlAdmin): creates databases and logins, runs migrations and
/// reads/writes the platform database. Never used for an organization's banking screens.</item>
/// <item>Per-organization connections: each organization has its own MySQL login that can only SELECT and EXECUTE in its own
/// database, so a bug in one request can never read another organization's data.</item>
/// </list>
/// </summary>
public sealed class PlatformDb(IConfiguration configuration, IOptions<PlatformOptions> options, IHostEnvironment environment)
{
    private readonly PlatformOptions settings = options.Value;

    public string PlatformDatabase => settings.Database;

    private MySqlConnectionStringBuilder AdminBuilder()
    {
        var raw = configuration.GetConnectionString("MySqlAdmin");
        if (string.IsNullOrWhiteSpace(raw))
            throw new InvalidOperationException("ConnectionStrings:MySqlAdmin is required (an account that can create databases, users and routines).");
        return new MySqlConnectionStringBuilder(raw) { AllowUserVariables = true, Database = "" };
    }

    public async Task<MySqlConnection> OpenAdminAsync(string? database = null)
    {
        var builder = AdminBuilder();
        builder.Database = database ?? "";
        var connection = new MySqlConnection(builder.ConnectionString);
        await connection.OpenAsync();
        return connection;
    }

    public Task<MySqlConnection> OpenPlatformAsync() => OpenAdminAsync(settings.Database);

    public string TenantUser(Organization org) => $"txu_{org.OrgId}";

    /// <summary>Derives the organization's MySQL password from the platform secret, so it never has to be stored.</summary>
    public string TenantPassword(Organization org)
    {
        var secret = settings.TenantSecret;
        if (string.IsNullOrWhiteSpace(secret))
        {
            if (!environment.IsDevelopment())
                throw new InvalidOperationException("Platform:TenantSecret is required outside Development.");
            secret = "development-only-tenant-secret";
        }
        var mac = HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), Encoding.UTF8.GetBytes($"tenant:{org.OrgId}:{org.DbName}"));
        // Base64url plus a fixed suffix keeps upper, lower, digit and symbol for MySQL password-strength policies.
        return Convert.ToBase64String(mac).TrimEnd('=').Replace('+', '-').Replace('/', '_') + "!a9Z";
    }

    public string TenantConnectionString(Organization org)
    {
        var builder = AdminBuilder();
        builder.UserID = TenantUser(org);
        builder.Password = TenantPassword(org);
        builder.Database = org.DbName;
        builder.AllowUserVariables = false;
        return builder.ConnectionString;
    }
}
