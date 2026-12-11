using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Models.Accounts;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Controllers;

public partial class CustomersController
{
    public IActionResult Deposit() => AccountForm("Deposit", new DepositForm { IdempotencyKey = Guid.NewGuid() });
    [HttpPost]
    public IActionResult Deposit(DepositForm form)
    {
        var data = Data;
        var account = data.Accounts.Find(a => a.Number == form.Number);
        if (form.IdempotencyKey == Guid.Empty) ProblemWith("Reload the deposit form for a new request key.");
        if (data.Deposits.TryGetValue(form.IdempotencyKey, out var receipt))
        {
            if (receipt.Actor != Actor || receipt.Number != form.Number || receipt.Amount != form.Amount || receipt.Description != form.Description)
                ProblemWith("This request key has already been used with different details.");
            else { Success($"Deposit already recorded · {receipt.Reference}"); return RedirectToAction("Deposit"); }
        }
        if (account?.Status != "Active") ProblemWith("Choose an active customer account.");
        if (form.Amount != decimal.Round(form.Amount, 2)) ProblemWith("Enter an amount with at most two decimal places.");
        if (account?.Type == "Wallet" && account.Balance + form.Amount > account.WalletMax) ProblemWith("Deposit exceeds the wallet maximum.");
        if (!ModelState.IsValid) return AccountForm("Deposit", form);
        string reference = $"TRX-{Display.Today:yyyyMMdd}-{data.Deposits.Count + 1:000000}";
        account!.Balance += form.Amount;
        account.Activity.Add(new(reference, Display.Now, form.Description.Trim(), form.Amount, false));
        data.Deposits.Add(form.IdempotencyKey, new(Actor, form.Number, form.Amount, form.Description, reference));
        Save(data); Success($"Deposit {reference} recorded. New balance {Display.Money(account.Balance)}.");
        return RedirectToAction("Deposit");
    }
}
