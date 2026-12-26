using System.Globalization;
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;

namespace Transactra.Web.Infrastructure;

public static class SignInHelper
{
    /// <summary>Signs a user in to the current organization. The cookie carries the organization's slug and is rejected elsewhere.</summary>
    public static Task SignInAsync(HttpContext context, int userId, string name, string email, IEnumerable<string> roles,
        (int UserId, string Name)? practiceBy = null)
    {
        var org = Transactra.Web.Platform.TenantContext.Require(context);
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, userId.ToString(CultureInfo.InvariantCulture)),
            new(ClaimTypes.Name, name),
            new(ClaimTypes.Email, email),
            new(Transactra.Web.Platform.PlatformAuth.OrgClaim, org.Slug)
        };
        if (practiceBy is { } by)
        {
            claims.Add(new(Transactra.Web.Platform.PlatformAuth.PracticeByClaim, by.UserId.ToString(CultureInfo.InvariantCulture)));
            claims.Add(new(Transactra.Web.Platform.PlatformAuth.PracticeByNameClaim, by.Name));
        }
        claims.AddRange(roles.Select(role => new Claim(ClaimTypes.Role, role)));
        return context.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme,
            new ClaimsPrincipal(new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme)));
    }

    public static string HomeUrlFor(ClaimsPrincipal user)
    {
        if (user.IsInRole(Roles.Administrator)) return "/Reports/Dashboard";
        if (user.IsInRole(Roles.ComplianceAnalyst)) return "/Alerts";
        if (user.IsInRole(Roles.OperationsOfficer)) return "/Onboarding/Queue";
        if (user.IsInRole(Roles.Customer)) return "/MyAccounts";
        return "/";
    }
}
