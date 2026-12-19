using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

public sealed class AccountController : ScreenController
{
    public IActionResult Login() => ComingSoon("Log in", "FR-02", "Mohammed");
    public IActionResult Register() => ComingSoon("Sign up", "FR-01", "Mohammed");
    [Authorize] public IActionResult ChangePassword() => ComingSoon("Change password", "FR-02", "Mohammed");

    [HttpPost, Authorize]
    public async Task<IActionResult> Logout()
    {
        HttpContext.Session.Clear();
        await HttpContext.SignOutAsync();
        return RedirectToAction("Index", "Home");
    }
}
