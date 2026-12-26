using Microsoft.Extensions.Options;

namespace Transactra.Web.Platform;

/// <summary>
/// Works out which organization a request is for from its host name:
/// <c>{RootDomain}</c> (and www.) is the platform site, <c>{slug}.{RootDomain}</c> is an organization, any other host is
/// looked up as an organization's custom domain. Unknown or unavailable organizations get a friendly page.
/// </summary>
public sealed class TenantResolutionMiddleware(RequestDelegate next, IOptions<PlatformOptions> options)
{
    private readonly string root = options.Value.RootDomain.Trim().ToLowerInvariant();

    public async Task InvokeAsync(HttpContext context, OrganizationStore organizations)
    {
        var path = context.Request.Path;
        if (path.StartsWithSegments("/health") || path.StartsWithSegments("/css") || path.StartsWithSegments("/js") || path.StartsWithSegments("/lib") || path.StartsWithSegments("/img"))
        {
            await next(context);
            return;
        }

        var host = context.Request.Host.Host.ToLowerInvariant();
        if (host == root || host == "www." + root || host == "127.0.0.1" || host == "::1" && root == "localhost")
        {
            TenantContext.Set(context, null);
            if (path == "/") context.Request.Path = "/site"; // the platform home page
            await next(context);
            return;
        }

        string? slug = null;
        if (host.EndsWith("." + root, StringComparison.Ordinal))
        {
            slug = host[..^(root.Length + 1)];
            if (slug.Contains('.')) slug = null; // only one label below the root domain
        }

        var org = await organizations.FindByHostAsync(slug, host);
        if (org is null || org.Status is not (OrganizationStatus.Active or OrganizationStatus.Suspended))
        {
            context.Response.StatusCode = StatusCodes.Status404NotFound;
            await UnavailablePage(context, "We couldn't find that organization",
                "Check the address, or find your organization from the Transactra home page.");
            return;
        }
        if (org.Status == OrganizationStatus.Suspended)
        {
            context.Response.StatusCode = StatusCodes.Status503ServiceUnavailable;
            await UnavailablePage(context, $"{org.Name} is temporarily unavailable",
                "This organization's workspace has been paused by the platform operator. Contact your administrator.");
            return;
        }

        TenantContext.Set(context, org);
        await next(context);
    }

    private Task UnavailablePage(HttpContext context, string title, string message)
    {
        var scheme = context.Request.Scheme;
        var port = context.Request.Host.Port is int p && p is not (80 or 443) ? ":" + p : "";
        var home = $"{scheme}://{root}{port}/";
        context.Response.ContentType = "text/html; charset=utf-8";
        return context.Response.WriteAsync($$"""
            <!doctype html><html lang="en" data-bs-theme="dark"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
            <title>{{System.Net.WebUtility.HtmlEncode(title)}} · Transactra</title>
            <link rel="stylesheet" href="/lib/bootstrap/dist/css/bootstrap.min.css"><link rel="stylesheet" href="/css/transactra.css"></head>
            <body><main class="tx-standalone"><div class="tx-standalone-card">
            <a class="tx-brand mb-4" href="{{home}}"><span class="tx-brand-mark" aria-hidden="true">T</span><span class="tx-brand-name">Transactra</span></a>
            <h1 class="h3">{{System.Net.WebUtility.HtmlEncode(title)}}</h1><p class="text-secondary">{{System.Net.WebUtility.HtmlEncode(message)}}</p>
            <a class="btn btn-primary" href="{{home}}">Go to Transactra</a></div></main></body></html>
            """);
    }
}
