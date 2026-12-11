using System.Globalization;
using System.Text;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator,ComplianceAnalyst,OperationsOfficer")]
public sealed partial class ReportsController : DemoController
{
    private static readonly Dictionary<string, string> AllTabs = new()
    {
        ["a"] = "Daily volume", ["b"] = "Transfer status", ["c"] = "Alert activity", ["d"] = "Cases",
        ["e"] = "Balances", ["f"] = "Applications", ["g"] = "Latest reconciliation"
    };

    [Authorize(Roles = "Administrator")]
    public IActionResult Dashboard()
    {
        var compliance = Samples(ComplianceSamples.Create);
        var onboarding = Samples(OnboardingSamples.Create);
        var report = Samples(ReportsSamples.Create);
        var trend = report.Daily(Display.Today.AddDays(-29), Display.Today);
        return View(new DashboardViewModel(trend[^1].Count, trend[^1].Value,
            onboarding.Applications.Count(a => a.Status is "Submitted" or "UnderReview"),
            compliance.Alerts.Count(a => a.Status == "New"), compliance.Cases.Count(c => !c.Finished),
            LatestReconciliationLabel(report), trend));
    }

    public IActionResult Index(ReportFilter filter)
    {
        var tabs = VisibleTabs();
        var report = filter.Report ?? tabs.Keys.First();
        if (!tabs.ContainsKey(report)) return Forbid();
        var range = Range(filter);
        var table = ModelState.IsValid ? Table(report, range.From, range.To) : new ReportTable(tabs[report], [], []);
        return View(new ReportPage(filter with { Report = report, From = range.From, To = range.To }, tabs, table));
    }

    public IActionResult ExportCsv(string report, ReportFilter filter)
    {
        if (!VisibleTabs().ContainsKey(report)) return Forbid();
        var range = Range(filter);
        if (!ModelState.IsValid) return BadRequest("Check the date range.");
        var table = Table(report, range.From, range.To);
        var csv = new StringBuilder();
        csv.AppendLine(string.Join(",", table.Headers.Select(CsvValue)));
        foreach (var line in table.Lines)
            csv.AppendLine(string.Join(",", line.Cells.Select(CsvValue)));
        return File(Encoding.UTF8.GetBytes(csv.ToString()), "text/csv; charset=utf-8", $"transactra-{report}.csv");
    }

    private Dictionary<string, string> VisibleTabs() => AllTabs.Where(pair => User.IsInRole("Administrator")
        || (User.IsInRole("OperationsOfficer") && pair.Key is "a" or "b" or "f")
        || (User.IsInRole("ComplianceAnalyst") && pair.Key is "c" or "d")).ToDictionary();

    private (DateOnly From, DateOnly To) Range(ReportFilter filter)
    {
        var to = filter.To ?? Display.Today;
        var from = filter.From ?? to.AddDays(-Math.Min(29, to.DayNumber));
        if (to.DayNumber - from.DayNumber is < 0 or > 365)
            ProblemWith("Choose an inclusive date range of up to 366 days.");
        return (from, to);
    }

    private static string CsvValue(object? cell)
    {
        var value = Convert.ToString(cell, CultureInfo.InvariantCulture) ?? "";
        if (cell is string && value.TrimStart().FirstOrDefault() is '=' or '+' or '-' or '@') value = "'" + value;
        return "\"" + value.Replace("\"", "\"\"") + "\"";
    }

    private ReportTable Table(string report, DateOnly from, DateOnly to)
    {
        bool InRange(DateTime stamp) => DateOnly.FromDateTime(stamp) >= from && DateOnly.FromDateTime(stamp) <= to;
        var data = Samples(ReportsSamples.Create);
        var transfers = data.Transfers.Where(t => InRange(t.When)).ToList();
        switch (report)
        {
            case "a":
                return new(AllTabs[report], ["Day", "Transfers", "Total (EGP)"], data.Daily(from, to)
                    .Select(r => new ReportLine(r.Date.ToString("dd MMM"), r.Count, r.Date.ToString("yyyy-MM-dd"), r.Count, r.Value)).ToList());
            case "b":
                var status = transfers.GroupBy(t => (t.Type, t.Status, t.RejectionCode))
                    .Select(g => new StatusSummaryRow(g.Key.Type, g.Key.Status, g.Key.RejectionCode, g.Count(), g.Sum(t => t.Amount)));
                return new(AllTabs[report], ["Type", "Status", "Rejection reason", "Count", "Total (EGP)"], status
                    .OrderByDescending(r => r.Count).Select(r => new ReportLine($"{r.Type} · {r.Status}", r.Count,
                        r.Type, r.Status, r.RejectionCode, r.Count, r.Value)).ToList());
            case "c":
                var compliance = Samples(ComplianceSamples.Create);
                var alerts = compliance.Alerts.Where(a => InRange(a.Created)).ToList();
                int total = transfers.Count(t => t.Type == "Internal" && t.Status == "Completed");
                string rate = total == 0 ? "Alert rate unavailable for this period." : $"Alert rate {(decimal)alerts.Count / total:P1}";
                return new(AllTabs[report], ["Rule", "Status", "Count"], alerts.GroupBy(a => (a.RuleId, a.Status))
                    .Select(g => new AlertsByRuleRow(compliance.Rules.Single(r => r.Id == g.Key.RuleId).Name, g.Key.Status, g.Count()))
                    .Select(r => new ReportLine($"{r.Rule} · {r.Status}", r.Count, r.Rule, r.Status, r.Count)).ToList(), rate);
            case "d":
                var users = Samples(UsersSamples.Create);
                return new(AllTabs[report], ["Status", "Analyst", "Count", "Average days to resolve"], Samples(ComplianceSamples.Create).Cases
                    .Where(c => InRange(c.Opened)).GroupBy(c => (c.Status, c.Assignee))
                    .Select(g => new CaseSummaryRow(g.Key.Status, users.Users.Find(u => u.Id == g.Key.Assignee)?.Name ?? "Unassigned",
                        g.Count(), g.Where(c => c.Finished).Select(c => (decimal?)(c.Notes.Max(n => n.When) - c.Opened).TotalDays).Average()))
                    .Select(r => new ReportLine($"{r.Status} · {r.Analyst}", r.Count, r.Status, r.Analyst, r.Count, r.AverageDays)).ToList());
            case "e":
                var balances = Samples(AccountsSamples.Create).Accounts.GroupBy(a => a.Type)
                    .Select(g => new BalanceSummaryRow(g.Key, "Customers", g.Count(), g.Sum(a => a.Balance))).ToList();
                balances.Add(new BalanceSummaryRow("Checking", "Bank Funding", 1, -balances.Sum(b => b.Total)));
                return new(AllTabs[report], ["Account type", "Owner", "Accounts", "Balance (EGP)"], balances
                    .Select(r => new ReportLine($"{r.AccountType} · {r.Owner}", r.Total, r.AccountType, r.Owner, r.Count, r.Total)).ToList(),
                    "Current balance snapshot");
            case "f":
                return new(AllTabs[report], ["Status", "Applications", "Average decision hours"], Samples(OnboardingSamples.Create).Applications
                    .Where(a => InRange(a.Submitted)).GroupBy(a => a.Status)
                    .Select(g => new ApplicationSummaryRow(g.Key, g.Count(), g.Where(a => a.Status is "Approved" or "Rejected" or "Returned")
                        .Select(a => (decimal?)(a.Timeline[^1].When - a.Submitted).TotalHours).Average()))
                    .Select(r => new ReportLine(r.Status, r.Count, r.Status, r.Count, r.AverageHours)).ToList());
            default:
                return ReconciliationTable(data);
        }
    }

    private static ReconciliationRunRow LatestRun(ReportsSamples data) => data.Runs.MaxBy(r => r.When)!;
    private static string LatestReconciliationLabel(ReportsSamples data) => LatestRun(data).Status;

    private static ReportTable ReconciliationTable(ReportsSamples data)
    {
        var run = LatestRun(data);
        return new("Latest reconciliation", ["Time", "Status", "Accounts", "Transfers", "Exceptions"],
            [new("Latest run exceptions", run.Exceptions.Count, run.When.ToString("yyyy-MM-dd HH:mm"),
                run.Status, run.Accounts, run.Transfers, run.Exceptions.Count)], $"Run by {run.RunBy}");
    }
}
