using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class DemoDataController : ScreenController
{
    public IActionResult Index() => ComingSoon("Generate demo data", "FR-30", "Mohammed");
}
