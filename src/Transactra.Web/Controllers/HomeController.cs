using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Controllers;
public class HomeController : Controller
{
    public IActionResult Index() => User.Identity?.IsAuthenticated == true ? LocalRedirect(SignInHelper.HomeUrlFor(User)) : View();
    public IActionResult Error() => View();
    public IActionResult AccessDenied() => StatusCode(403, "Your role does not have access to this screen.");
}
