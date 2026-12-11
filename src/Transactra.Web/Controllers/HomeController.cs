using Microsoft.AspNetCore.Mvc;
namespace Transactra.Web.Controllers;
public class HomeController : Controller
{
    public IActionResult Index() => View();
    [Route("/Account/Login")] public IActionResult Login() => View("Index");
    public IActionResult AccessDenied() => StatusCode(403, "Your role does not have access to this screen.");
}
