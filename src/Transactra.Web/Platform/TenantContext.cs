namespace Transactra.Web.Platform;

/// <summary>
/// The organization the current request belongs to, resolved from the host name by <see cref="TenantResolutionMiddleware"/>.
/// Null on the platform site (root domain). Flows through async calls, so the data layer and display helpers can read it.
/// </summary>
public static class TenantContext
{
    private static readonly AsyncLocal<Organization?> CurrentOrganization = new();
    private const string ItemKey = "Transactra.Organization";

    public static Organization? Current => CurrentOrganization.Value;

    public static void Set(HttpContext context, Organization? organization)
    {
        CurrentOrganization.Value = organization;
        context.Items[ItemKey] = organization;
    }

    /// <summary>Runs work (provisioning, background jobs) in the context of an organization.</summary>
    public static async Task<T> RunAsAsync<T>(Organization organization, Func<Task<T>> work)
    {
        var previous = CurrentOrganization.Value;
        CurrentOrganization.Value = organization;
        try { return await work(); }
        finally { CurrentOrganization.Value = previous; }
    }

    public static Organization? Get(HttpContext context) => context.Items.TryGetValue(ItemKey, out var value) ? value as Organization : null;

    public static Organization Require(HttpContext context) =>
        Get(context) ?? throw new InvalidOperationException("This page belongs to an organization, but none was resolved for this host.");
}
