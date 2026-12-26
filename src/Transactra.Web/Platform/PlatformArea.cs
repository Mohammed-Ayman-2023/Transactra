using System.Security.Claims;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;

namespace Transactra.Web.Platform;

/// <summary>Marks controllers that belong to the platform site (root domain) rather than to an organization.</summary>
[AttributeUsage(AttributeTargets.Class)]
public sealed class PlatformAreaAttribute : Attribute;

/// <summary>Marks actions (error pages) that work on both the platform site and organization sites.</summary>
[AttributeUsage(AttributeTargets.Class | AttributeTargets.Method)]
public sealed class AnySiteAttribute : Attribute;

/// <summary>
/// Keeps the two sites apart: organization screens only run on an organization's host and platform screens only on the
/// root domain. Anything else is a 404, so an organization URL can never reach platform pages and vice versa.
/// </summary>
public static class SiteScope
{
    /// <summary>
    /// The same rule as middleware, placed right after routing so it runs before sign-in redirects:
    /// an organization URL on the platform host (or the reverse) is a plain 404, never a login page.
    /// </summary>
    public static async Task Middleware(HttpContext context, Func<Task> next)
    {
        var endpoint = context.GetEndpoint();
        if (endpoint is not null && endpoint.Metadata.GetMetadata<AnySiteAttribute>() is null
            && endpoint.Metadata.GetMetadata<Microsoft.AspNetCore.Mvc.Controllers.ControllerActionDescriptor>() is not null)
        {
            var isPlatform = endpoint.Metadata.GetMetadata<PlatformAreaAttribute>() is not null;
            if (isPlatform != (TenantContext.Get(context) is null))
            {
                context.Response.StatusCode = StatusCodes.Status404NotFound;
                return;
            }
        }
        await next();
    }
}

public sealed class SiteScopeResourceFilter : IResourceFilter
{
    public void OnResourceExecuting(ResourceExecutingContext context)
    {
        if (context.ActionDescriptor.EndpointMetadata.OfType<AnySiteAttribute>().Any()) return;
        var isPlatformController = context.ActionDescriptor.EndpointMetadata.OfType<PlatformAreaAttribute>().Any();
        var org = TenantContext.Get(context.HttpContext);
        if (isPlatformController != (org is null)) context.Result = new NotFoundResult();
    }

    public void OnResourceExecuted(ResourceExecutedContext context) { }
}

public static class PlatformAuth
{
    public const string Scheme = "Platform";
    public const string OrgClaim = "transactra:org";
    public const string PracticeByClaim = "transactra:practice-by";
    public const string PracticeByNameClaim = "transactra:practice-by-name";

    /// <summary>A sign-in cookie is only valid on the organization that issued it.</summary>
    public static Task ValidateOrganization(CookieValidatePrincipalContext context)
    {
        var org = TenantContext.Get(context.HttpContext);
        var claimed = context.Principal?.FindFirstValue(OrgClaim);
        if (org is null || !string.Equals(claimed, org.Slug, StringComparison.Ordinal)) context.RejectPrincipal();
        return Task.CompletedTask;
    }
}
