using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Extensions.Options;
using Transactra.Web.Platform;

namespace Transactra.Web.Controllers;

/// <summary>The public platform site on the root domain: product page, organization sign-up and "find your organization".</summary>
[PlatformArea]
public sealed class SiteController(OrganizationStore organizations, Migrator migrator, EmailSender email,
    IPasswordHasher<object> hasher, IOptions<PlatformOptions> options, ILogger<SiteController> logger) : Controller
{
    private readonly PlatformOptions settings = options.Value;

    [HttpGet("/site")]
    public IActionResult Index()
    {
        ViewBag.DemoUrl = string.IsNullOrWhiteSpace(settings.PublicDemoOrganization) ? null : OrgUrl(settings.PublicDemoOrganization, "/Training");
        ViewBag.AllowSignup = settings.AllowPublicSignup;
        return View();
    }

    [HttpGet("/signup")]
    public IActionResult Signup()
    {
        if (!settings.AllowPublicSignup) return NotFound();
        ViewBag.RootDomain = settings.RootDomain;
        return View(new SignupForm());
    }

    [HttpPost("/signup"), EnableRateLimiting("auth")]
    public async Task<IActionResult> Signup(SignupForm form)
    {
        if (!settings.AllowPublicSignup) return NotFound();
        ViewBag.RootDomain = settings.RootDomain;
        form.Slug = (string.IsNullOrWhiteSpace(form.Slug) ? Slugs.Suggest(form.OrganizationName ?? "") : form.Slug.Trim()).ToLowerInvariant();
        if (!Slugs.IsValid(form.Slug))
            ModelState.AddModelError(nameof(form.Slug), "Use 3 to 40 lower-case letters, digits or hyphens (no reserved words like www or admin).");
        else if (await organizations.SlugTakenAsync(form.Slug))
            ModelState.AddModelError(nameof(form.Slug), "That address is taken. Try another.");
        if (!SignupForm.Currencies.ContainsKey(form.Currency)) ModelState.AddModelError(nameof(form.Currency), "Choose a currency from the list.");
        if (!ModelState.IsValid) return View(form);

        var org = await organizations.CreateAsync(form.Slug, form.OrganizationName!.Trim(), form.Currency, "#34E39A", form.Email!.Trim().ToLowerInvariant());
        try
        {
            await migrator.ProvisionAsync(org, form.Email!, form.Name!, hasher.HashPassword(new object(), form.Password!), form.TrainingData);
        }
        catch (Exception ex)
        {
            logger.LogError(ex, "Sign-up for {Slug} failed", form.Slug);
            ModelState.AddModelError("", "We couldn't finish setting up your organization. Please try again in a minute.");
            return View(form);
        }
        var url = OrgUrl(org.Slug, "/Account/Login");
        await email.SendAsync(org.OrgId, form.Email!, $"Welcome to Transactra, {form.Name}",
            $"Hello {form.Name},\n\nYour organization {org.Name} is ready.\nSign in here: {url}\n\n" +
            (form.TrainingData ? "We loaded the training dataset, so you can use Practice as to try every role straight away.\n" : "") +
            "\nThe Transactra team");
        return RedirectToAction(nameof(Created), new { slug = org.Slug });
    }

    [HttpGet("/signup/done")]
    public async Task<IActionResult> Created(string slug)
    {
        var org = await organizations.FindBySlugAsync(slug);
        if (org is null) return NotFound();
        ViewBag.LoginUrl = OrgUrl(org.Slug, "/Account/Login");
        ViewBag.Address = OrgUrl(org.Slug, "/").TrimEnd('/');
        return View(org);
    }

    [HttpGet("/find")]
    public IActionResult Find() => View(new FindOrganizationForm());

    [HttpPost("/find"), EnableRateLimiting("auth")]
    public async Task<IActionResult> Find(FindOrganizationForm form)
    {
        var slug = form.Slug?.Trim().ToLowerInvariant() ?? "";
        var org = Slugs.IsValid(slug) || slug == settings.PublicDemoOrganization ? await organizations.FindBySlugAsync(slug) : null;
        if (org is null || !org.IsActive)
        {
            ModelState.AddModelError(nameof(form.Slug), "We couldn't find an active organization at that address.");
            return View(form);
        }
        return Redirect(OrgUrl(org.Slug, "/Account/Login"));
    }

    [HttpGet("/legal/{page}")]
    public IActionResult Legal(string page) => page is "terms" or "privacy" or "security" ? View("Legal", page) : NotFound();

    private string OrgUrl(string slug, string path)
    {
        var port = Request.Host.Port is int p && p is not (80 or 443) ? ":" + p : "";
        return $"{Request.Scheme}://{slug}.{settings.RootDomain}{port}{path}";
    }
}

public sealed class SignupForm
{
    public static readonly Dictionary<string, string> Currencies = new()
    {
        ["EGP"] = "Egyptian pound (EGP)", ["USD"] = "US dollar (USD)", ["EUR"] = "Euro (EUR)", ["GBP"] = "Pound sterling (GBP)",
        ["SAR"] = "Saudi riyal (SAR)", ["AED"] = "UAE dirham (AED)", ["KES"] = "Kenyan shilling (KES)", ["NGN"] = "Nigerian naira (NGN)",
        ["INR"] = "Indian rupee (INR)", ["CAD"] = "Canadian dollar (CAD)"
    };

    [Required, StringLength(100, MinimumLength = 2), Display(Name = "Organization name")] public string? OrganizationName { get; set; }
    [Display(Name = "Workspace address")] public string? Slug { get; set; }
    [Required, Display(Name = "Currency")] public string Currency { get; set; } = "EGP";
    [Required, StringLength(100, MinimumLength = 2), Display(Name = "Your name")] public string? Name { get; set; }
    [Required, EmailAddress, StringLength(256), Display(Name = "Work email")] public string? Email { get; set; }
    [Required, DataType(DataType.Password), StringLength(100, MinimumLength = 8),
     RegularExpression(@"^(?=.*[A-Z])(?=.*[a-z])(?=.*\d).+$", ErrorMessage = "Use at least one upper-case letter, one lower-case letter and one digit."),
     Display(Name = "Password")] public string? Password { get; set; }
    [Display(Name = "Load the training dataset (recommended): 40 customers, 291 transfers, fraud alerts and cases")] public bool TrainingData { get; set; } = true;
    [Range(typeof(bool), "true", "true", ErrorMessage = "Accept the terms to continue."), Display(Name = "I accept the terms and understand Transactra uses simulated money only")]
    public bool AcceptTerms { get; set; }
}

public sealed class FindOrganizationForm
{
    [Required, Display(Name = "Organization address")] public string? Slug { get; set; }
}
