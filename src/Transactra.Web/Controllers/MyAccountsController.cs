using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Customer)]
public sealed class MyAccountsController(Db db) : ScreenController
{
    private readonly AccountsRepository repository = new(db);

    public async Task<IActionResult> Index()
    {
        var profile = await repository.ProfileAsync(User.GetUserId());
        return profile?.Customer.Status == "Active" ? View(profile) : RedirectToAction("Index", "Application");
    }

    public async Task<IActionResult> History(string number)
    {
        if (string.IsNullOrEmpty(number) || number.Length != 12 || number.Any(c => !char.IsAsciiDigit(c))) return NotFound();
        var actor = User.GetUserId();
        var profile = await repository.ProfileAsync(actor);
        if (profile?.Accounts.Any(a => a.Number == number) != true) return NotFound();
        ViewBag.AccountNumber = number;
        return View(await repository.ActivityAsync(actor, number, history: true));
    }
}
