using System.Globalization;
using System.Text;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator,ComplianceAnalyst,OperationsOfficer")]
public sealed class ReportsController(Db db) : ScreenController
{
    private readonly ReportsRepository repository = new(db);

    private static readonly Dictionary<string, string> AllTabs = new()
    {
        ["a"] = "Daily volume", ["b"] = "Transfer status", ["c"] = "Alert activity", ["d"] = "Cases",
        ["e"] = "Balances", ["f"] = "Applications", ["g"] = "Latest reconciliation"
    };

    [Authorize(Roles = Roles.Administrator)]
    public async Task<IActionResult> Dashboard() => View(await repository.GetDashboardAsync());

    public async Task<IActionResult> Index(ReportFilter filter)
    {
        var tabs = VisibleTabs();
        var report = filter.Report ?? tabs.Keys.First();
        if (!tabs.ContainsKey(report)) return Forbid();
        var range = Range(filter);
        var table = ModelState.IsValid ? await TableAsync(report, range.From, range.To) : new ReportTable(tabs[report], [], []);
        return View(new ReportPage(filter with { Report = report, From = range.From, To = range.To }, tabs, table));
    }

    public async Task<IActionResult> ExportCsv(string report, ReportFilter filter)
    {
        if (!VisibleTabs().ContainsKey(report)) return Forbid();
        var range = Range(filter);
        if (!ModelState.IsValid) return BadRequest("Check the date range.");
        var table = await TableAsync(report, range.From, range.To);
        var csv = new StringBuilder();
        csv.AppendLine(string.Join(",", table.Headers.Select(CsvValue)));
        foreach (var line in table.Lines)
            csv.AppendLine(string.Join(",", line.Cells.Select(CsvValue)));
        return File(Encoding.UTF8.GetBytes(csv.ToString()), "text/csv; charset=utf-8", $"transactra-{report}.csv");
    }

    private Dictionary<string, string> VisibleTabs() => AllTabs.Where(pair => User.IsInRole(Roles.Administrator)
        || (User.IsInRole(Roles.OperationsOfficer) && pair.Key is "a" or "b" or "f")
        || (User.IsInRole(Roles.ComplianceAnalyst) && pair.Key is "c" or "d")).ToDictionary();

    private (DateOnly From, DateOnly To) Range(ReportFilter filter)
    {
        var to = filter.To ?? DateOnly.FromDateTime(DateTime.UtcNow);
        var from = filter.From ?? to.AddDays(-Math.Min(29, to.DayNumber));
        if (to.DayNumber - from.DayNumber is < 0 or > 365)
            ModelState.AddModelError(string.Empty, "Choose an inclusive date range of up to 366 days.");
        return (from, to);
    }

    private static string CsvValue(object? cell)
    {
        var value = Convert.ToString(cell, CultureInfo.InvariantCulture) ?? "";
        if (cell is string && value.TrimStart().FirstOrDefault() is '=' or '+' or '-' or '@') value = "'" + value;
        return "\"" + value.Replace("\"", "\"\"") + "\"";
    }

    private async Task<ReportTable> TableAsync(string report, DateOnly from, DateOnly to)
    {
        switch (report)
        {
            case "a":
                var daily = await repository.GetDailyVolumeAsync(from, to);
                return new(AllTabs[report], ["Day", "Transfers", $"Total ({Display.Currency})"],
                    daily.Select(r => new ReportLine(r.Date.ToString("dd MMM"), r.Count, r.Date.ToString("yyyy-MM-dd"), r.Count, r.Value)).ToList());
            case "b":
                var status = await repository.GetTransferStatusSummaryAsync(from, to);
                return new(AllTabs[report], ["Type", "Status", "Rejection reason", "Count", $"Total ({Display.Currency})"],
                    status.Select(r => new ReportLine($"{r.Type} · {r.Status}", r.Count, r.Type, r.Status, r.RejectionCode, r.Count, r.Value)).ToList());
            case "c":
                var (alerts, rate) = await repository.GetAlertsByRuleAsync(from, to);
                var rateText = rate is null ? "Alert rate unavailable for this period." : $"Alert rate: {rate:N2} per 100 completed internal transfers";
                return new(AllTabs[report], ["Rule", "Status", "Count"],
                    alerts.Select(r => new ReportLine($"{r.Rule} · {r.Status}", r.Count, r.Rule, r.Status, r.Count)).ToList(), rateText);
            case "d":
                var cases = await repository.GetCaseSummaryAsync(from, to);
                return new(AllTabs[report], ["Status", "Analyst", "Count", "Average days to resolve"],
                    cases.Select(r => new ReportLine($"{r.Status} · {r.Analyst}", r.Count, r.Status, r.Analyst, r.Count, r.AverageDays)).ToList());
            case "e":
                var balances = await repository.GetBalanceSummaryAsync();
                return new(AllTabs[report], ["Account type", "Owner", "Accounts", $"Balance ({Display.Currency})"],
                    balances.Select(r => new ReportLine($"{r.AccountType} · {r.Owner}", r.Total, r.AccountType, r.Owner, r.Count, r.Total)).ToList(),
                    "Current balance snapshot");
            case "f":
                var apps = await repository.GetApplicationSummaryAsync(from, to);
                return new(AllTabs[report], ["Status", "Applications", "Average decision hours"],
                    apps.Select(r => new ReportLine(r.Status, r.Count, r.Status, r.Count, r.AverageHours)).ToList());
            default:
                var run = await repository.GetLatestReconciliationAsync();
                if (run is null)
                    return new("Latest reconciliation", ["Time", "Status", "Accounts", "Transfers", "Exceptions"], [], "No reconciliation runs recorded yet.");
                return new("Latest reconciliation", ["Time", "Status", "Accounts", "Transfers", "Exceptions"],
                    [new("Latest run exceptions", run.Exceptions.Count, run.When.ToString("yyyy-MM-dd HH:mm"),
                        run.Status, run.Accounts, run.Transfers, run.Exceptions.Count)], $"Run by {run.RunBy}");
        }
    }
}
