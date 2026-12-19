using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class ReversalsController : ScreenController
{
    public IActionResult Index() => ComingSoon("Reverse transfer", "FR-20", "Mohammed");
}
