using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Transfers;

namespace Transactra.Web.Controllers;

// Mohammed: FR-01 sign up, FR-02 log in (lockout after 5 failures for 15 min), change password
public sealed class AccountController(TransfersRepository repo, IPasswordHasher<object> hasher) : ScreenController
{
    private static readonly object Subject = new();

    [AllowAnonymous] public IActionResult Login(string? returnUrl) => View(new LoginForm { ReturnUrl = returnUrl });

    [HttpPost, AllowAnonymous]
    public async Task<IActionResult> Login(LoginForm form)
    {
        if (!ModelState.IsValid) return View(form);
        const string generic = "The email or password is incorrect.";
        var user = await repo.FindLoginAsync(form.Email);
        if (user is null) { ModelState.AddModelError("", generic); return View(form); }
        if (user.Status != "Active") { ModelState.AddModelError("", "This account is deactivated. Contact an administrator."); return View(form); }
        if (user.LockoutEndAt > DateTime.Now) { ModelState.AddModelError("", "Too many failed attempts. Try again in 15 minutes."); return View(form); }
        var ok = hasher.VerifyHashedPassword(Subject, user.PasswordHash, form.Password) != PasswordVerificationResult.Failed;
        var result = await repo.RecordLoginAsync(user.UserId, ok);
        if (!ok)
        {
            ModelState.AddModelError("", result.Code == "LOCKED_OUT" ? "Too many failed attempts. Try again in 15 minutes." : generic);
            return View(form);
        }
        await SignInHelper.SignInAsync(HttpContext, user.UserId, user.DisplayName, user.Email, user.Roles.Split(',', StringSplitOptions.RemoveEmptyEntries));
        if (user.MustChangePassword) return RedirectToAction(nameof(ChangePassword));
        if (!string.IsNullOrEmpty(form.ReturnUrl) && Url.IsLocalUrl(form.ReturnUrl)) return LocalRedirect(form.ReturnUrl);
        return LocalRedirect(user.Roles.Contains(Roles.Administrator) ? "/Reports/Dashboard" : user.Roles.Contains(Roles.ComplianceAnalyst) ? "/Alerts"
            : user.Roles.Contains(Roles.OperationsOfficer) ? "/Onboarding/Queue" : "/MyAccounts");
    }

    [AllowAnonymous] public IActionResult Register() => View(new RegisterForm());

    [HttpPost, AllowAnonymous]
    public async Task<IActionResult> Register(RegisterForm form)
    {
        if (!ModelState.IsValid) return View(form);
        var result = await repo.RegisterAsync(form.Email, form.DisplayName.Trim(), hasher.HashPassword(Subject, form.Password));
        if (!result.Ok) { ModelState.AddModelError(nameof(form.Email), "That email address is already registered."); return View(form); }
        var userId = Convert.ToInt32(result.Outputs["@UserId"]);
        await SignInHelper.SignInAsync(HttpContext, userId, form.DisplayName.Trim(), form.Email.Trim().ToLowerInvariant(), [Roles.Customer]);
        Success("Welcome to Transactra. Complete your application to open an account.");
        return Redirect("/Application");
    }

    [Authorize] public IActionResult ChangePassword() => View(new ChangePasswordForm());

    [HttpPost, Authorize]
    public async Task<IActionResult> ChangePassword(ChangePasswordForm form)
    {
        if (!ModelState.IsValid) return View(form);
        var userId = User.GetUserId();
        var hash = await repo.GetHashAsync(userId);
        if (hash is null || hasher.VerifyHashedPassword(Subject, hash, form.Current) == PasswordVerificationResult.Failed)
        { ModelState.AddModelError(nameof(form.Current), "The current password is incorrect."); return View(form); }
        await repo.SetPasswordAsync(userId, hasher.HashPassword(Subject, form.New));
        Success("Your password was changed.");
        return LocalRedirect(SignInHelper.HomeUrlFor(User));
    }

    [HttpPost, Authorize]
    public async Task<IActionResult> Logout()
    {
        HttpContext.Session.Clear();
        await HttpContext.SignOutAsync();
        return RedirectToAction("Index", "Home");
    }
}
