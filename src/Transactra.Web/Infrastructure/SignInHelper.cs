using System.Globalization;
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;

namespace Transactra.Web.Infrastructure;

public static class SignInHelper
{
    public static Task SignInAsync(HttpContext context, int userId, string name, string email, IEnumerable<string> roles)
    {
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, userId.ToString(CultureInfo.InvariantCulture)),
            new(ClaimTypes.Name, name),
            new(ClaimTypes.Email, email)
        };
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
