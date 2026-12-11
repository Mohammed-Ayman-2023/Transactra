using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Accounts;
using Transactra.Web.SampleData;
namespace Transactra.Web.Controllers;

[Authorize(Roles = "OperationsOfficer")]
public partial class CustomersController : DemoController
{
    private AccountsSamples Data => Samples(AccountsSamples.Create);
    private List<CustomerSearchRow> Customers => Data.Customers(Samples(OnboardingSamples.Create));
    public IActionResult Search(string? q)
    {
        var data = Data; ViewBag.Query = q; q = q?.Trim() ?? "";
        return View(Customers.Where(c => new[] { c.Name, c.Email, c.Phone }.Any(v => v.Contains(q, StringComparison.OrdinalIgnoreCase))
            || data.Accounts.Any(a => a.CustomerId == c.Id && a.Number.Contains(q))).OrderBy(c => c.Name).ToList());
    }
    public IActionResult Profile(int id) => Customers.Find(c => c.Id == id) is { } c ? View(Data.Profile(c)) : NotFound();
    private IActionResult OpenForm(OpenAccountForm form)
    {
        ViewBag.Customers = Customers.Where(c => c.Status == "Active").ToList();
        return View("OpenAccount", form);
    }
    public IActionResult OpenAccount(int? customerId) => OpenForm(new() { CustomerId = customerId ?? 0 });
    [HttpPost]
    public IActionResult OpenAccount(OpenAccountForm form)
    {
        var data = Data; var customer = Customers.Find(c => c.Id == form.CustomerId);
        if (customer?.Status != "Active") ProblemWith("Choose an approved customer.");
        if (data.Accounts.Count(a => a.CustomerId == form.CustomerId && a.Type == form.Type && a.Status != "Closed") >= (form.Type == "Savings" ? 2 : 1))
            ProblemWith("This customer already holds the maximum open accounts of this type.");
        if (form.Type == "Checking" && form.Overdraft > 0 && customer?.Tier is not (2 or 3)) ProblemWith("Overdraft requires Tier 2 or 3.");
        if (form.Type == "Savings" && string.IsNullOrWhiteSpace(form.Interest)) ProblemWith("Enter an interest-rate label.");
        if (form.Overdraft != decimal.Round(form.Overdraft, 2) || form.WalletMax != decimal.Round(form.WalletMax, 2)) ProblemWith("Use at most two decimal places.");
        if (!ModelState.IsValid) return OpenForm(form);
        var prefix = form.Type switch { "Checking" => "10", "Savings" => "20", _ => "30" };
        var sequence = data.Accounts.Max(a => int.Parse(a.Number[2..])) + 1;
        var account = new AccountCardViewModel
        {
            Number = $"{prefix}{sequence:0000000000}",
            Type = form.Type,
            CustomerId = form.CustomerId,
            Interest = form.Type == "Savings" ? form.Interest : null,
            WalletMax = form.WalletMax,
            Overdraft = form.Type == "Checking" ? form.Overdraft : 0
        };
        data.Accounts.Add(account); Save(data); Success($"Opened {account.Type} account {account.Number}.");
        return RedirectToAction("Profile", new { id = form.CustomerId });
    }
    private IActionResult AccountForm(string view, object form)
    {
        var customers = Customers.ToDictionary(c => c.Id);
        ViewBag.Options = Data.Accounts.Where(a => view == "Deposit" ? a.Status == "Active" : a.Status != "Closed")
            .ToDictionary(a => a.Number, a => $"{customers[a.CustomerId].Name} · {a.Number} · {a.Type}");
        return View(view, form);
    }
    public IActionResult ChangeStatus(string? number) => AccountForm("ChangeStatus", new ChangeStatusForm { Number = number ?? "" });
    [HttpPost]
    public IActionResult ChangeStatus(ChangeStatusForm form)
    {
        var data = Data; var a = data.Accounts.Find(a => a.Number == form.Number);
        var allowed = form.ActionName switch
        {
            "Freeze" => a?.Status == "Active",
            "Unfreeze" => a?.Status == "Frozen",
            "Close" => a is { Balance: 0, OpenAlert: false } && a.Status != "Closed",
            _ => false
        };
        if (!allowed) ProblemWith("Invalid transition. Closure requires zero balance and no open alerts or cases.");
        if (!ModelState.IsValid) return AccountForm("ChangeStatus", form);
        a!.Status = form.ActionName switch { "Freeze" => "Frozen", "Unfreeze" => "Active", _ => "Closed" };
        a.StatusReason = form.Reason.Trim(); Save(data); Success($"{a.Number} is now {a.Status}.");
        return RedirectToAction("Profile", new { id = a.CustomerId });
    }
}
