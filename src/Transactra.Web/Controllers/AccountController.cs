using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Transactra.Web.Data;
using Transactra.Web.Platform;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Transfers;

namespace Transactra.Web.Controllers;

// Mohammed: FR-01 sign up, FR-02 log in (lockout after 5 failures for 15 min), change password
public sealed class AccountController(TransfersRepository repo, AccessRepository access, EmailSender email, IPasswordHasher<object> hasher,
    IWebHostEnvironment environment) : ScreenController
{
    private static readonly object Subject = new();

    [AllowAnonymous] public IActionResult Login(string? returnUrl) => View(new LoginForm { ReturnUrl = returnUrl });

    [HttpPost, AllowAnonymous, EnableRateLimiting("auth")]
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

    [HttpPost, AllowAnonymous, EnableRateLimiting("auth")]
    public async Task<IActionResult> Register(RegisterForm form)
    {
        if (!ModelState.IsValid) return View(form);
        var result = await repo.RegisterAsync(form.Email, form.DisplayName.Trim(), hasher.HashPassword(Subject, form.Password));
        if (!result.Ok) { ModelState.AddModelError(nameof(form.Email), "That email address is already registered."); return View(form); }
        var userId = Convert.ToInt32(result.Outputs["@UserId"]);
        await SignInHelper.SignInAsync(HttpContext, userId, form.DisplayName.Trim(), form.Email.Trim().ToLowerInvariant(), [Roles.Customer]);
        Success($"Welcome to {TenantContext.Require(HttpContext).Name}. Complete your application to open an account.");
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

    // ---------------- Password reset and invitations ----------------

    [AllowAnonymous] public IActionResult ForgotPassword() => View(new ForgotPasswordForm());

    [HttpPost, AllowAnonymous, EnableRateLimiting("auth")]
    public async Task<IActionResult> ForgotPassword(ForgotPasswordForm form)
    {
        if (!ModelState.IsValid) return View(form);
        var org = TenantContext.Require(HttpContext);
        var user = await repo.FindLoginAsync(form.Email);
        // Same answer whether or not the address exists, so the form cannot be used to discover accounts.
        if (user is { Status: "Active" })
        {
            var (result, token) = await access.CreateTokenAsync(null, user.UserId, "PasswordReset", 60);
            if (result.Ok)
            {
                var link = Url.Action(nameof(ResetPassword), "Account", new { token }, Request.Scheme)!;
                await email.SendAsync(org.OrgId, user.Email, $"Reset your {org.Name} password",
                    $"Hello {user.DisplayName},\n\nSomeone asked to reset the password for your {org.Name} account on Transactra.\n" +
                    $"Choose a new password here (the link works once, for 60 minutes):\n\n{link}\n\nIf this wasn't you, ignore this email.");
                if (environment.IsDevelopment()) TempData["DevLink"] = link;
            }
        }
        Success("If that address has an account, we've sent a link to reset the password. It expires in 60 minutes.");
        return RedirectToAction(nameof(Login));
    }

    [AllowAnonymous]
    public async Task<IActionResult> ResetPassword(string token) => await TokenView(token, "PasswordReset");

    [AllowAnonymous]
    public async Task<IActionResult> AcceptInvite(string token) => await TokenView(token, "Invite");

    private async Task<IActionResult> TokenView(string token, string purpose)
    {
        if (string.IsNullOrWhiteSpace(token) || !await access.TokenUsableAsync(token, purpose))
        {
            Error("This link has expired or was already used. Ask for a new one.");
            return RedirectToAction(purpose == "Invite" ? nameof(Login) : nameof(ForgotPassword));
        }
        return View("SetPassword", new SetPasswordForm { Token = token, Purpose = purpose });
    }

    [HttpPost, AllowAnonymous, EnableRateLimiting("auth")]
    public async Task<IActionResult> SetPassword(SetPasswordForm form)
    {
        if (form.Purpose is not ("Invite" or "PasswordReset")) return BadRequest();
        if (!ModelState.IsValid) return View("SetPassword", form);
        var result = await access.ConsumeTokenAsync(form.Token, form.Purpose, hasher.HashPassword(Subject, form.New));
        if (!result.Ok)
        {
            Error("This link has expired or was already used. Ask for a new one.");
            return RedirectToAction(nameof(Login));
        }
        Success(form.Purpose == "Invite" ? "Your password is set. Log in to get started." : "Your password was reset. Log in with the new password.");
        return RedirectToAction(nameof(Login));
    }

    [HttpPost, Authorize]
    public async Task<IActionResult> Logout()
    {
        HttpContext.Session.Clear();
        await HttpContext.SignOutAsync();
        return RedirectToAction("Index", "Home");
    }
}
