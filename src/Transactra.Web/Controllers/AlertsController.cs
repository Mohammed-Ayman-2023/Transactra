using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "ComplianceAnalyst")]
public sealed class AlertsController : DemoController
{
    private ComplianceSamples Data => Samples(ComplianceSamples.Create);

    public IActionResult Index(AlertFilter filter)
    {
        var data = Data;
        ViewBag.Filter = filter;
        ViewBag.Rules = data.Rules;
        return View(data.Alerts.Where(a => (filter.Severity == null || a.Severity == filter.Severity)
            && (filter.Rule == null || a.RuleId == filter.Rule)
            && (filter.Status switch { "All" => true, null => a.Status != "Closed", _ => a.Status == filter.Status }))
            .OrderByDescending(a => a.SeverityRank).ThenBy(a => a.Created).ToList());
    }

    public IActionResult Details(int id)
    {
        var data = Data;
        return data.Alerts.Find(a => a.Id == id) is { } alert ? Page(data, alert) : NotFound();
    }

    [HttpPost]
    public IActionResult Close(CloseAlertForm form)
    {
        var data = Data;
        var alert = data.Alerts.Find(a => a.Id == form.Id);
        if (alert == null) return NotFound();
        if (alert.Status == "Closed") return Conflict("This alert is already closed.");
        if (!ModelState.IsValid) return Page(data, alert);
        alert.Status = "Closed";
        alert.Disposition = "FalsePositive";
        alert.Reason = form.Reason.Trim();
        Save(data);
        Success("Closed the alert as a false positive.");
        return RedirectToAction(nameof(Details), new { id = alert.Id });
    }

    private IActionResult Page(ComplianceSamples data, AlertRow alert) =>
        View("Details", new AlertDetailViewModel(alert, data.Rules.Single(r => r.Id == alert.RuleId),
            data.Cases.Find(c => c.Id == alert.CaseId)?.Number));
}
