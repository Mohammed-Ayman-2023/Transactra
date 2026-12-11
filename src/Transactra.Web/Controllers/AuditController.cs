using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator,ComplianceAnalyst")]
public sealed class AuditController : DemoController
{
    public IActionResult Index([FromQuery] Models.Reports.AuditFilter filter)
    {
        ViewBag.Filter = filter;
        var visible = Samples(ReportsSamples.Create).Audit.Where(a => User.IsInRole("Administrator") || a.EntityType == "Case").ToList();
        ViewBag.Actors = visible.Select(a => a.Actor).Distinct().Order().ToList();
        ViewBag.Entities = visible.Select(a => a.EntityType).Distinct().Order().ToList();
        ViewBag.Actions = visible.Select(a => a.Action).Distinct().Order().ToList();
        var rows = visible.Where(row => (filter.From == null || DateOnly.FromDateTime(row.When) >= filter.From)
            && (filter.To == null || DateOnly.FromDateTime(row.When) <= filter.To)
            && (filter.Actor == null || row.Actor == filter.Actor)
            && (filter.Entity == null || row.EntityType == filter.Entity)
            && (filter.Action == null || row.Action == filter.Action)
            && (filter.Outcome == null || row.Outcome == filter.Outcome));
        return View(rows.OrderByDescending(r => r.When).ToList());
    }
}
