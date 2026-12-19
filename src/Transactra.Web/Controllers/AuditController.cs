using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator,ComplianceAnalyst")]
public sealed class AuditController(Db db) : ScreenController
{
    private readonly ReportsRepository repository = new(db);

    public async Task<IActionResult> Index([FromQuery] AuditFilter filter)
    {
        ViewBag.Filter = filter;
        var isAdmin = User.IsInRole(Roles.Administrator);
        var allVisible = await repository.SearchAuditAsync(isAdmin, new AuditFilter(null, null, null, null, null, null));
        ViewBag.Actors = allVisible.Select(a => a.Actor).Distinct().Order().ToList();
        ViewBag.Entities = allVisible.Select(a => a.EntityType).Distinct().Order().ToList();
        ViewBag.Actions = allVisible.Select(a => a.Action).Distinct().Order().ToList();

        var rows = await repository.SearchAuditAsync(isAdmin, filter);
        return View(rows);
    }
}
