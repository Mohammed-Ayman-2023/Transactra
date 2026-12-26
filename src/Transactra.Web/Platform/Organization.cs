using System.Text.RegularExpressions;

namespace Transactra.Web.Platform;

public sealed record Organization(
    int OrgId, string Slug, string Name, string DbName, string Status, string Plan, string Currency,
    string AccentColor, string OwnerEmail, string? CustomDomain, bool HasTrainingData, string? SchemaVersion, DateTime CreatedAt)
{
    public bool IsActive => Status == OrganizationStatus.Active;
}

public static class OrganizationStatus
{
    public const string Provisioning = "Provisioning";
    public const string Active = "Active";
    public const string Suspended = "Suspended";
    public const string Failed = "Failed";
}

public static partial class Slugs
{
    // Reserved so organization addresses never shadow platform or infrastructure hosts.
    private static readonly HashSet<string> Reserved = new(StringComparer.OrdinalIgnoreCase)
    {
        "www", "app", "api", "admin", "platform", "status", "mail", "smtp", "help", "docs", "support", "static", "cdn",
        "assets", "login", "signup", "billing", "transactra", "root", "system", "test", "staging", "dev"
    };

    [GeneratedRegex("^[a-z0-9]([a-z0-9-]{1,38}[a-z0-9])$")] private static partial Regex ValidSlug();
    [GeneratedRegex("[^a-z0-9]+")] private static partial Regex NonAlphanumeric();

    public static bool IsValid(string? slug) => slug is not null && ValidSlug().IsMatch(slug) && !slug.Contains("--") && !Reserved.Contains(slug);

    public static string Suggest(string name)
    {
        var slug = NonAlphanumeric().Replace(name.ToLowerInvariant(), "-").Trim('-');
        if (slug.Length > 40) slug = slug[..40].Trim('-');
        return slug.Length < 3 ? (slug + "-bank").Trim('-') : slug;
    }

    public static string DatabaseFor(string slug) => "tx_" + slug.Replace('-', '_');
}
