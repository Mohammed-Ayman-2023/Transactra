using System.Globalization;
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Options;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Platform;

namespace Transactra.Web.Controllers;

/// <summary>
/// "Practice as": administrators of an organization with the training dataset sign in as one of the seeded personas to
/// rehearse a role. Each switch is audited, and the persona's session remembers who started it so they can return.
/// On the public demo organization anyone may switch persona (no account needed).
/// </summary>
[AllowAnonymous]
public sealed class TrainingController(AccessRepository access, IOptions<PlatformOptions> options) : ScreenController
{
    private bool IsPublicDemo => string.Equals(TenantContext.Require(HttpContext).Slug, options.Value.PublicDemoOrganization, StringComparison.OrdinalIgnoreCase);
    private bool IsPractising => User.HasClaim(c => c.Type == PlatformAuth.PracticeByClaim);
    private bool CanPractise => IsPublicDemo || User.IsInRole(Roles.Administrator) && !IsPractising || IsPractising;

    public async Task<IActionResult> Index()
    {
        if (!CanPractise) return User.Identity?.IsAuthenticated == true ? Forbid() : Challenge();
        var org = TenantContext.Require(HttpContext);
        ViewBag.PublicDemo = IsPublicDemo;
        ViewBag.HasTrainingData = org.HasTrainingData;
        return View(org.HasTrainingData ? await access.PersonasAsync() : []);
    }

    [HttpPost]
    public async Task<IActionResult> Start(int id)
    {
        if (!CanPractise) return Forbid();
        (int UserId, string Name)? practiceBy = null;
        if (IsPractising)
        {
            // Switching from one persona to another keeps the original administrator.
            practiceBy = (int.Parse(User.FindFirstValue(PlatformAuth.PracticeByClaim)!, CultureInfo.InvariantCulture), User.FindFirstValue(PlatformAuth.PracticeByNameClaim) ?? "");
        }
        else if (!IsPublicDemo) practiceBy = (User.GetUserId(), User.GetDisplayName());

        var result = practiceBy is { } admin ? await access.StartPracticeAsync(admin.UserId, id) : await access.AuditPublicPracticeAsync(id);
        var persona = await access.UserForSignInAsync(id);
        var personas = await access.PersonasAsync();
        if (!result.Ok || persona is null || personas.All(p => p.UserId != id))
        {
            ErrorFor(result.Ok ? "USER_NOT_FOUND" : result.Code);
            return RedirectToAction(nameof(Index));
        }
        var (name, email, roles) = persona.Value;
        await SignInHelper.SignInAsync(HttpContext, id, name, email, roles.Split(',', StringSplitOptions.RemoveEmptyEntries), practiceBy);
        HttpContext.Session.Clear();
        var signedIn = new ClaimsPrincipal(new ClaimsIdentity(roles.Split(',', StringSplitOptions.RemoveEmptyEntries).Select(r => new Claim(ClaimTypes.Role, r)), "x"));
        var home = SignInHelper.HomeUrlFor(signedIn);
        if (home == "/MyAccounts" && !personas.Any(p => p.UserId == id && p.Label.Contains("accounts", StringComparison.OrdinalIgnoreCase))) home = "/Application";
        return LocalRedirect(home);
    }

    /// <summary>Ends a practice session and signs the administrator back in as themselves.</summary>
    [HttpPost]
    public async Task<IActionResult> Return()
    {
        if (!IsPractising)
        {
            await HttpContext.SignOutAsync();
            return RedirectToAction(nameof(Index));
        }
        var adminId = int.Parse(User.FindFirstValue(PlatformAuth.PracticeByClaim)!, CultureInfo.InvariantCulture);
        var admin = await access.UserForSignInAsync(adminId);
        await HttpContext.SignOutAsync();
        if (admin is null) return RedirectToAction("Login", "Account");
        var (name, email, roles) = admin.Value;
        await SignInHelper.SignInAsync(HttpContext, adminId, name, email, roles.Split(',', StringSplitOptions.RemoveEmptyEntries));
        Success("You're back in your own account.");
        return RedirectToAction(nameof(Index));
    }
}
