using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Accounts;

namespace Transactra.Web.Controllers;

public partial class CustomersController
{
    public Task<IActionResult> Deposit() =>
        AccountForm("Deposit", new DepositForm { IdempotencyKey = Guid.NewGuid() });

    [HttpPost]
    public async Task<IActionResult> Deposit(DepositForm form)
    {
        if (form.IdempotencyKey == Guid.Empty) ModelState.AddModelError("", "Reload the deposit form for a new request key.");
        if (form.Amount != decimal.Round(form.Amount, 2)) ModelState.AddModelError("", "Use at most two decimal places.");
        if (!ModelState.IsValid) return await AccountForm("Deposit", form);
        var account = (await repository.OptionsAsync(Actor, form.Number)).SingleOrDefault();
        if (account == null)
        {
            ModelState.AddModelError("", "Choose an open account.");
            return await AccountForm("Deposit", form);
        }
        var result = await repository.DepositAsync(Actor, account.Id, form);
        if (!result.Ok)
        {
            ModelState.AddModelError("", ResultMessages.For(result.Code));
            return await AccountForm("Deposit", form);
        }
        Success($"Deposit confirmed · {result.Outputs["@ReferenceNo"]}");
        return RedirectToAction(nameof(Deposit));
    }
}
