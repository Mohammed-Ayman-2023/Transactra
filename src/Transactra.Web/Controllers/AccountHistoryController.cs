using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator")]
public sealed class AccountHistoryController : DemoController
{
    public IActionResult Index(BalanceAsOfForm filter)
    {
        var account = filter.Account ?? ReportsSamples.AccountNumbers[1];
        var asOf = filter.AsOf ?? Display.Today;
        var from = filter.From ?? Display.Today.AddDays(-6);
        var to = filter.To ?? Display.Today;
        if (from > to) ProblemWith("The statement start date must be on or before the end date.");
        if (!ReportsSamples.AccountNumbers.Contains(account)) ProblemWith("Choose an account from the list.");
        if (!ModelState.IsValid)
            return View(new AccountHistoryPage(filter, ReportsSamples.AccountNumbers, null, []));
        var ledger = Samples(ReportsSamples.Create).Statement(account);
        var balance = ledger.LastOrDefault(r => DateOnly.FromDateTime(r.When) <= asOf)?.BalanceAfter ?? 0;
        var rows = ledger.Where(r => DateOnly.FromDateTime(r.When) >= from && DateOnly.FromDateTime(r.When) <= to);
        return View(new AccountHistoryPage(new(account, asOf, from, to), ReportsSamples.AccountNumbers, balance, rows.ToList()));
    }
}
