using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator")]
public sealed class ReconciliationController : DemoController
{
    private ReportsSamples Data => Samples(ReportsSamples.Create);
    public IActionResult Index() => View(Data.Runs.OrderByDescending(r => r.When).ToList());

    public IActionResult Details(int runId) => Data.Runs.Find(r => r.Id == runId) is { } run ? View(run) : NotFound();

    [HttpPost]
    public IActionResult Run()
    {
        var data = Data;
        var id = data.Runs.Max(r => r.Id) + 1;
        var name = Samples(UsersSamples.Create).Users.Find(u => u.Id == Actor)?.Name ?? User.Identity!.Name!;
        var balances = ReportsSamples.AccountNumbers.Select(a => data.Statement(a).LastOrDefault()?.BalanceAfter ?? 0).ToList();
        var posted = data.Transfers.Count(t => t.Status == "Completed");
        var exceptions = new List<Models.Reports.ReconciliationExceptionRow>();
        if (balances.Sum() != 0) exceptions.Add(new("GlobalImbalance", null, null, 0, balances.Sum()));
        string status = exceptions.Count == 0 ? "Pass" : "Exceptions";
        data.Runs.Add(new(id, Display.Now, name, status, balances.Count, posted, exceptions));
        data.RecordAudit(name, "ReconciliationRun", "Reconciliation", $"Run {id}", new { status, transfers = posted });
        Save(data);
        Success($"Sample checks finished · {status}.");
        return RedirectToAction(nameof(Details), new { runId = id });
    }
}
