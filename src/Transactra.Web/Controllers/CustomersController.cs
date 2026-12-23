using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Accounts;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.OperationsOfficer)]
public partial class CustomersController(Db db) : ScreenController
{
    private readonly AccountsRepository repository = new(db);
    private int Actor => User.GetUserId();

    public async Task<IActionResult> Search(string? q)
    {
        ViewBag.Query = q;
        return View(await repository.SearchAsync(Actor, q));
    }

    public async Task<IActionResult> Profile(int id) =>
        await repository.ProfileAsync(Actor, id) is { } profile ? View(profile) : NotFound();

    public Task<IActionResult> OpenAccount(int? customerId) =>
        OpenForm(new OpenAccountForm { CustomerId = customerId ?? 0 });

    [HttpPost]
    public async Task<IActionResult> OpenAccount(OpenAccountForm form)
    {
        if (form.Overdraft != decimal.Round(form.Overdraft, 2) || form.WalletMax != decimal.Round(form.WalletMax, 2))
            ModelState.AddModelError("", "Use at most two decimal places.");
        if (!ModelState.IsValid) return await OpenForm(form);
        var result = await repository.OpenAsync(Actor, form);
        if (!result.Ok)
        {
            ModelState.AddModelError("", ResultMessages.For(result.Code));
            return await OpenForm(form);
        }
        Success($"Opened account {result.Outputs["@AccountNumber"]}.");
        return RedirectToAction(nameof(Profile), new { id = form.CustomerId });
    }

    public Task<IActionResult> ChangeStatus(string? number) =>
        AccountForm("ChangeStatus", new ChangeStatusForm { Number = number ?? "" });

    [HttpPost]
    public async Task<IActionResult> ChangeStatus(ChangeStatusForm form)
    {
        if (!ModelState.IsValid) return await AccountForm("ChangeStatus", form);
        var account = (await repository.OptionsAsync(Actor, form.Number)).SingleOrDefault();
        if (account == null)
        {
            ModelState.AddModelError("", "Choose an open account.");
            return await AccountForm("ChangeStatus", form);
        }
        var status = form.ActionName switch { "Freeze" => "Frozen", "Unfreeze" => "Active", _ => "Closed" };
        var result = await repository.ChangeStatusAsync(Actor, account.Id, status, form.Reason);
        if (!result.Ok)
        {
            ModelState.AddModelError("", ResultMessages.For(result.Code));
            return await AccountForm("ChangeStatus", form);
        }
        Success($"{account.Number} is now {status}.");
        return RedirectToAction(nameof(Profile), new { id = account.CustomerId });
    }

    private async Task<IActionResult> OpenForm(OpenAccountForm form)
    {
        ViewBag.Customers = (await repository.SearchAsync(Actor)).Where(c => c.Status == "Active").ToList();
        return View("OpenAccount", form);
    }

    private async Task<IActionResult> AccountForm(string view, object form)
    {
        ViewBag.Options = (await repository.OptionsAsync(Actor)).Where(a => view != "Deposit" || a.Status == "Active")
            .ToDictionary(a => a.Number, a => $"{a.Customer} · {a.Number} · {a.Type}");
        return View(view, form);
    }
}
