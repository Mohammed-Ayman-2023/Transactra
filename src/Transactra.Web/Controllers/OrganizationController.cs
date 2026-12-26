using System.ComponentModel.DataAnnotations;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.Extensions.Options;
using Transactra.Web.Infrastructure;
using Transactra.Web.Platform;

namespace Transactra.Web.Controllers;

/// <summary>An organization administrator's own workspace settings: name, brand colour, address and sandbox reset.</summary>
[Authorize(Roles = Roles.Administrator)]
public sealed partial class OrganizationController(OrganizationStore organizations, Migrator migrator, IOptions<PlatformOptions> options) : ScreenController
{
    public override void OnActionExecuting(ActionExecutingContext context)
    {
        // Practice personas and public-demo visitors can look around but never change the organization itself.
        var org = TenantContext.Require(HttpContext);
        var practising = User.HasClaim(c => c.Type == PlatformAuth.PracticeByClaim);
        var publicDemo = string.Equals(org.Slug, options.Value.PublicDemoOrganization, StringComparison.OrdinalIgnoreCase);
        if ((practising || publicDemo) && HttpMethods.IsPost(context.HttpContext.Request.Method))
        {
            Error(publicDemo ? "The public demo workspace can't be changed. Create your own organization to try these settings." : "Return to your own account to change organization settings.");
            context.Result = RedirectToAction(nameof(Index));
        }
        ViewBag.ReadOnly = practising || publicDemo;
        base.OnActionExecuting(context);
    }

    public IActionResult Index()
    {
        var org = TenantContext.Require(HttpContext);
        ViewBag.Org = org;
        return View(new OrganizationSettingsForm { Name = org.Name, AccentColor = org.AccentColor });
    }

    [HttpPost]
    public async Task<IActionResult> Index(OrganizationSettingsForm form)
    {
        var org = TenantContext.Require(HttpContext);
        if (!ModelState.IsValid) { ViewBag.Org = org; return View(form); }
        await organizations.UpdateAsync(org.OrgId, name: form.Name.Trim(), accentColor: form.AccentColor.ToUpperInvariant());
        await organizations.LogEventAsync(org.OrgId, User.GetDisplayName(), "OrganizationSettingsChanged", details: new { form.Name, form.AccentColor });
        Success("Organization settings saved.");
        return RedirectToAction(nameof(Index));
    }

    public IActionResult Sandbox()
    {
        ViewBag.Org = TenantContext.Require(HttpContext);
        return View(new SandboxResetForm { TrainingData = true });
    }

    [HttpPost]
    public async Task<IActionResult> Sandbox(SandboxResetForm form)
    {
        var org = TenantContext.Require(HttpContext);
        if (!string.Equals(form.ConfirmSlug?.Trim(), org.Slug, StringComparison.Ordinal))
            ModelState.AddModelError(nameof(form.ConfirmSlug), $"Type {org.Slug} to confirm.");
        if (!ModelState.IsValid) { ViewBag.Org = org; return View(form); }
        var newUserId = await migrator.ResetAsync(org, User.GetUserId(), form.TrainingData, User.GetDisplayName());
        // The administrator was re-created in the fresh database with a new id: refresh the sign-in.
        await SignInHelper.SignInAsync(HttpContext, newUserId, User.GetDisplayName(), User.FindFirst(System.Security.Claims.ClaimTypes.Email)?.Value ?? "", [Roles.Administrator]);
        Success(form.TrainingData
            ? "The sandbox was reset and the training dataset loaded. Use Practice as to try each role."
            : "The sandbox was reset. Only your administrator account remains.");
        return RedirectToAction(nameof(Index));
    }
}

public sealed partial class OrganizationSettingsForm
{
    [Required, StringLength(100, MinimumLength = 2), Display(Name = "Organization name")] public string Name { get; set; } = "";
    [Required, RegularExpression("^#[0-9A-Fa-f]{6}$", ErrorMessage = "Use a colour like #34E39A."), Display(Name = "Brand colour")]
    public string AccentColor { get; set; } = "#34E39A";
}

public sealed class SandboxResetForm
{
    [Display(Name = "Load the training dataset (40 customers, 291 transfers, alerts and cases)")] public bool TrainingData { get; set; }
    [Display(Name = "Type the organization address to confirm")] public string? ConfirmSlug { get; set; }
}
