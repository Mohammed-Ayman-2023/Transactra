using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Customer)]
public sealed class TransfersController : ScreenController
{
    public IActionResult Send() => ComingSoon("Send money", "FR-15–19", "Mohammed");
    public IActionResult History() => ComingSoon("Transfer history", "FR-21", "Mohammed");
    public IActionResult Receipt() => ComingSoon("Transfer receipt", "FR-21", "Mohammed");
}
