using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Platform;

namespace Transactra.Web.Controllers;

/// <summary>An organization's public front page (its customers' entry point) and the shared error pages.</summary>
public class HomeController : Controller
{
    public IActionResult Index() => User.Identity?.IsAuthenticated == true ? LocalRedirect(SignInHelper.HomeUrlFor(User)) : View();

    [AnySite] public IActionResult Error() => View();

    [AnySite] public IActionResult AccessDenied()
    {
        Response.StatusCode = StatusCodes.Status403Forbidden;
        return View();
    }
}
