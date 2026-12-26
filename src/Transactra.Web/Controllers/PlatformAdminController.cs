using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using MySqlConnector;
using Transactra.Web.Platform;

namespace Transactra.Web.Controllers;

/// <summary>The operator console for the people who run a Transactra deployment: organizations, health, email log.</summary>
[PlatformArea, Route("platform"), Authorize(AuthenticationSchemes = PlatformAuth.Scheme)]
public sealed class PlatformAdminController(OrganizationStore organizations, Migrator migrator, EmailSender email, PlatformDb db,
    IPasswordHasher<object> hasher) : Controller
{
    private static readonly object Subject = new();
    private string Actor => User.FindFirstValue(ClaimTypes.Email) ?? "platform";

    [HttpGet("login"), AllowAnonymous]
    public IActionResult Login(string? returnUrl) => View(new PlatformLoginForm { ReturnUrl = returnUrl });

    [HttpPost("login"), AllowAnonymous, EnableRateLimiting("auth")]
    public async Task<IActionResult> Login(PlatformLoginForm form)
    {
        if (!ModelState.IsValid) return View(form);
        await using var connection = await db.OpenPlatformAsync();
        await using var find = new MySqlCommand(
            "SELECT adminId, displayName, passwordHash, failedLoginCount, lockoutEndAt FROM platform_admins WHERE email = @e", connection);
        find.Parameters.AddWithValue("@e", form.Email!.Trim().ToLowerInvariant());
        int id = 0, failed = 0; string name = "", hash = ""; DateTime? lockout = null;
        await using (var r = await find.ExecuteReaderAsync())
            if (await r.ReadAsync()) { id = r.GetInt32(0); name = r.GetString(1); hash = r.GetString(2); failed = r.GetByte(3); lockout = r.IsDBNull(4) ? null : r.GetDateTime(4); }

        if (id == 0 || lockout > DateTime.UtcNow || hasher.VerifyHashedPassword(Subject, hash, form.Password!) == PasswordVerificationResult.Failed)
        {
            if (id != 0)
            {
                await using var fail = new MySqlCommand(
                    "UPDATE platform_admins SET failedLoginCount = LEAST(failedLoginCount + 1, 5), lockoutEndAt = IF(failedLoginCount + 1 >= 5, UTC_TIMESTAMP() + INTERVAL 15 MINUTE, lockoutEndAt) WHERE adminId = @id", connection);
                fail.Parameters.AddWithValue("@id", id);
                await fail.ExecuteNonQueryAsync();
            }
            await organizations.LogEventAsync(null, form.Email, "PlatformSignIn", "Failed");
            ModelState.AddModelError("", lockout > DateTime.UtcNow ? "Too many failed attempts. Try again in 15 minutes." : "The email or password is incorrect.");
            return View(form);
        }
        await using (var ok = new MySqlCommand("UPDATE platform_admins SET failedLoginCount = 0, lockoutEndAt = NULL, lastLoginAt = UTC_TIMESTAMP() WHERE adminId = @id", connection))
        {
            ok.Parameters.AddWithValue("@id", id);
            await ok.ExecuteNonQueryAsync();
        }
        var identity = new ClaimsIdentity([new(ClaimTypes.NameIdentifier, id.ToString()), new(ClaimTypes.Name, name), new(ClaimTypes.Email, form.Email!.Trim().ToLowerInvariant())], PlatformAuth.Scheme);
        await HttpContext.SignInAsync(PlatformAuth.Scheme, new ClaimsPrincipal(identity));
        await organizations.LogEventAsync(null, form.Email, "PlatformSignIn");
        return !string.IsNullOrEmpty(form.ReturnUrl) && Url.IsLocalUrl(form.ReturnUrl) ? LocalRedirect(form.ReturnUrl) : RedirectToAction(nameof(Index));
    }

    [HttpPost("logout")]
    public async Task<IActionResult> Logout()
    {
        await HttpContext.SignOutAsync(PlatformAuth.Scheme);
        return Redirect("/");
    }

    [HttpGet("")]
    public async Task<IActionResult> Index()
    {
        var orgs = await organizations.ListAsync();
        ViewBag.Stats = await organizations.StatsAsync(orgs);
        ViewBag.Events = await organizations.RecentEventsAsync(null, 15);
        return View(orgs);
    }

    [HttpGet("organizations/{id:int}")]
    public async Task<IActionResult> Organization(int id)
    {
        var org = await organizations.FindByIdAsync(id);
        if (org is null) return NotFound();
        ViewBag.Stats = (await organizations.StatsAsync([org])).GetValueOrDefault(org.OrgId);
        ViewBag.Events = await organizations.RecentEventsAsync(org.OrgId, 40);
        ViewBag.Url = OrgUrl(org.Slug);
        return View(org);
    }

    [HttpPost("organizations/{id:int}/status")]
    public async Task<IActionResult> SetStatus(int id, string status)
    {
        var org = await organizations.FindByIdAsync(id);
        if (org is null || status is not (OrganizationStatus.Active or OrganizationStatus.Suspended)) return NotFound();
        await organizations.UpdateAsync(id, status: status);
        await organizations.LogEventAsync(id, Actor, status == OrganizationStatus.Suspended ? "OrganizationSuspended" : "OrganizationActivated");
        TempData["Success"] = $"{org.Name} is now {status.ToLowerInvariant()}.";
        return RedirectToAction(nameof(Organization), new { id });
    }

    [HttpPost("organizations/{id:int}/plan")]
    public async Task<IActionResult> SetPlan(int id, string plan)
    {
        if (plan is not ("Sandbox" or "Team" or "Enterprise") || await organizations.FindByIdAsync(id) is null) return NotFound();
        await organizations.UpdateAsync(id, plan: plan);
        await organizations.LogEventAsync(id, Actor, "PlanChanged", details: new { plan });
        TempData["Success"] = $"Plan changed to {plan}.";
        return RedirectToAction(nameof(Organization), new { id });
    }

    [HttpPost("organizations/{id:int}/migrate")]
    public async Task<IActionResult> Migrate(int id)
    {
        var org = await organizations.FindByIdAsync(id);
        if (org is null) return NotFound();
        var version = await migrator.MigrateOrganizationAsync(org);
        await organizations.LogEventAsync(id, Actor, "OrganizationMigrated", details: new { version });
        TempData["Success"] = $"Schema is up to date ({version}).";
        return RedirectToAction(nameof(Organization), new { id });
    }

    [HttpPost("organizations/{id:int}/delete")]
    public async Task<IActionResult> Delete(int id, string confirmSlug)
    {
        var org = await organizations.FindByIdAsync(id);
        if (org is null) return NotFound();
        if (!string.Equals(confirmSlug?.Trim(), org.Slug, StringComparison.Ordinal))
        {
            TempData["Error"] = $"Type {org.Slug} to confirm deletion.";
            return RedirectToAction(nameof(Organization), new { id });
        }
        await migrator.DeleteOrganizationAsync(org, Actor);
        TempData["Success"] = $"{org.Name} and all its data were deleted.";
        return RedirectToAction(nameof(Index));
    }

    [HttpGet("emails")]
    public async Task<IActionResult> Emails()
    {
        ViewBag.SmtpConfigured = email.SmtpConfigured;
        return View(await email.RecentAsync(100));
    }

    private string OrgUrl(string slug)
    {
        var root = HttpContext.RequestServices.GetRequiredService<Microsoft.Extensions.Options.IOptions<PlatformOptions>>().Value.RootDomain;
        var port = Request.Host.Port is int p && p is not (80 or 443) ? ":" + p : "";
        return $"{Request.Scheme}://{slug}.{root}{port}";
    }
}

public sealed class PlatformLoginForm
{
    [Required, EmailAddress] public string? Email { get; set; }
    [Required, DataType(DataType.Password)] public string? Password { get; set; }
    public string? ReturnUrl { get; set; }
}
