using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class AccountHistoryController(Db db) : ScreenController
{
    private readonly ReportsRepository repository = new(db);
    private int Actor => User.GetUserId();

    public async Task<IActionResult> Index(BalanceAsOfForm filter)
    {
        var accounts = (await repository.GetAccountNumbersAsync()).ToArray();
        var account = filter.Account ?? (accounts.Length > 1 ? accounts[1] : accounts.FirstOrDefault() ?? "");
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var asOf = filter.AsOf ?? today;
        var from = filter.From ?? today.AddDays(-29);
        var to = filter.To ?? today;

        if (from > to) ModelState.AddModelError(string.Empty, "The statement start date must be on or before the end date.");
        if (!accounts.Contains(account)) ModelState.AddModelError(string.Empty, "Choose an account from the list.");
        if (!ModelState.IsValid)
            return View(new AccountHistoryPage(filter, accounts, null, null));

        var accountId = await repository.GetAccountIdByNumberAsync(account);
        if (accountId is null)
            return View(new AccountHistoryPage(filter, accounts, null, null));

        var balance = await repository.GetBalanceAsOfAsync(Actor, accountId.Value, asOf);
        var statement = await repository.GetStatementAsync(Actor, accountId.Value, from, to);
        return View(new AccountHistoryPage(new(account, asOf, from, to), accounts, balance, statement));
    }
}
