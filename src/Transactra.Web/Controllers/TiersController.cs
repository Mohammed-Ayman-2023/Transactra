using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Accounts;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class TiersController(Db db) : ScreenController
{
    private readonly AccountsRepository repository = new(db);
    private int Actor => User.GetUserId();
    public Task<IActionResult> Index() => TierPage();

    [HttpPost]
    public async Task<IActionResult> Edit(TierEditForm form)
    {
        if (form.Single != decimal.Round(form.Single, 2) || form.Daily != decimal.Round(form.Daily, 2))
            ModelState.AddModelError("", "Use at most two decimal places.");
        if (!ModelState.IsValid) return await TierPage();
        return await Complete(await repository.UpdateTierAsync(Actor, form), $"Updated Tier {form.TierId}.");
    }

    [HttpPost]
    public async Task<IActionResult> ChangeCustomerTier(ChangeCustomerTierForm form)
    {
        if (!ModelState.IsValid) return await TierPage();
        return await Complete(await repository.ChangeTierAsync(Actor, form), "Customer tier updated.");
    }

    private async Task<IActionResult> Complete(ProcResult result, string message)
    {
        if (!result.Ok)
        {
            ModelState.AddModelError("", ResultMessages.For(result.Code));
            return await TierPage();
        }
        Success(message);
        return RedirectToAction(nameof(Index));
    }

    private async Task<IActionResult> TierPage() => View("Index", new TiersViewModel(await repository.TiersAsync(Actor),
        (await repository.SearchAsync(Actor)).Where(c => c.Status == "Active").ToList()));
}
