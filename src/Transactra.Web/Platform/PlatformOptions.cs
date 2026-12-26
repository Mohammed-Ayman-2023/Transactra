namespace Transactra.Web.Platform;

/// <summary>Settings for the hosted, multi-organization deployment (section "Platform" in configuration).</summary>
public sealed class PlatformOptions
{
    public const string Section = "Platform";

    /// <summary>Host of the platform site. Organizations live at {slug}.{RootDomain}. "localhost" works locally (acme.localhost).</summary>
    public string RootDomain { get; set; } = "localhost";

    /// <summary>Name of the platform database that lists the organizations.</summary>
    public string Database { get; set; } = "transactra_platform";

    /// <summary>Secret used to derive each organization's MySQL password. Required outside Development; never change it after go-live
    /// without re-provisioning credentials (see docs/operations.md).</summary>
    public string TenantSecret { get; set; } = "";

    /// <summary>Host part of the per-organization MySQL logins ('%' = any host, or the app's network, e.g. '10.0.%').</summary>
    public string TenantUserHost { get; set; } = "%";

    /// <summary>Whether anyone can create an organization from the platform home page.</summary>
    public bool AllowPublicSignup { get; set; } = true;

    /// <summary>Slug of an organization whose training personas anyone may try without an account (marketing demo). Empty to disable.</summary>
    public string PublicDemoOrganization { get; set; } = "demo";

    /// <summary>Create the public demo organization (with training data) at startup when it does not exist.</summary>
    public bool SeedDemoOrganization { get; set; } = true;

    /// <summary>First platform administrator, created at startup when there is none.</summary>
    public string BootstrapAdminEmail { get; set; } = "";
    public string BootstrapAdminPassword { get; set; } = "";

    /// <summary>Folder with the SQL scripts (defaults to the "sql" folder copied next to the app).</summary>
    public string ScriptsPath { get; set; } = "";

    public string ResolveScriptsPath() =>
        string.IsNullOrWhiteSpace(ScriptsPath) ? Path.Combine(AppContext.BaseDirectory, "sql", "mysql") : ScriptsPath;
}

public sealed class SmtpOptions
{
    public const string Section = "Smtp";
    public string Host { get; set; } = "";
    public int Port { get; set; } = 587;
    public bool EnableSsl { get; set; } = true;
    public string UserName { get; set; } = "";
    public string Password { get; set; } = "";
    public string From { get; set; } = "Transactra <no-reply@transactra.app>";
}
