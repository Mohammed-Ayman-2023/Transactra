using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.ComplianceAnalyst + "," + Roles.Administrator)]   // admin: read (SRS 2.3.1); closing: compliance only
public sealed class AlertsController(Db db) : ScreenController
{
    private readonly ComplianceRepository repository = new(db);
    private int Actor => User.GetUserId();

    public async Task<IActionResult> Index(AlertFilter filter)
    {
        ViewBag.Filter = filter;
        ViewBag.Rules = await repository.GetRulesAsync();
        return View(await repository.GetAlertsAsync(filter));
    }

    public async Task<IActionResult> Details(int id)
    {
        var detail = await repository.GetAlertDetailAsync(id);
        return detail is null ? NotFound() : View(new AlertDetailViewModel(detail.Value.Alert, detail.Value.Rule, detail.Value.CaseNumber));
    }

    [Authorize(Roles = Roles.ComplianceAnalyst)]
    [HttpPost]
    public async Task<IActionResult> Close(CloseAlertForm form)
    {
        var detail = await repository.GetAlertDetailAsync(form.Id);
        if (detail is null) return NotFound();
        if (!ModelState.IsValid)
            return View("Details", new AlertDetailViewModel(detail.Value.Alert, detail.Value.Rule, detail.Value.CaseNumber));

        var result = await repository.DismissAlertAsync(Actor, form.Id, form.Reason.Trim());
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return View("Details", new AlertDetailViewModel(detail.Value.Alert, detail.Value.Rule, detail.Value.CaseNumber));
        }

        TempData["Success"] = "Closed the alert as a false positive.";
        return RedirectToAction(nameof(Details), new { id = form.Id });
    }
}
