using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.ComplianceAnalyst)]
public sealed class CasesController(Db db) : ScreenController
{
    private readonly ComplianceRepository repository = new(db);
    private int Actor => User.GetUserId();

    public async Task<IActionResult> Index()
    {
        var (cases, counts) = await repository.GetCasesAsync();
        ViewBag.Analysts = await repository.GetActiveAnalystsAsync();
        ViewBag.Counts = counts;
        return View(cases);
    }

    public async Task<IActionResult> Details(int id)
    {
        var detail = await repository.GetCaseDetailAsync(id, Actor);
        return detail is null ? NotFound() : View(detail);
    }

    [HttpPost]
    public async Task<IActionResult> Create(CreateCaseForm form)
    {
        var alertDetail = await repository.GetAlertDetailAsync(form.AlertId);
        if (alertDetail is null) return NotFound();
        if (!ModelState.IsValid)
            return View("~/Views/Alerts/Details.cshtml",
                new AlertDetailViewModel(alertDetail.Value.Alert, alertDetail.Value.Rule, alertDetail.Value.CaseNumber));

        var result = await repository.CreateCaseAsync(Actor, form.Title.Trim(), alertDetail.Value.Alert.Severity, form.AlertId);
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return View("~/Views/Alerts/Details.cshtml",
                new AlertDetailViewModel(alertDetail.Value.Alert, alertDetail.Value.Rule, alertDetail.Value.CaseNumber));
        }

        var caseId = (int)result.Outputs["@CaseId"]!;
        TempData["Success"] = $"Case {result.Outputs["@CaseNumber"]} opened.";
        return RedirectToAction(nameof(Details), new { id = caseId });
    }

    [HttpPost]
    public async Task<IActionResult> AddNote(AddNoteForm form)
    {
        var detail = await repository.GetCaseDetailAsync(form.Id, Actor);
        if (detail is null) return NotFound();
        if (!ModelState.IsValid) return View("Details", detail);

        var result = await repository.AddNoteAsync(Actor, form.Id, form.Note.Trim());
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return View("Details", detail);
        }

        TempData["Success"] = "Note added to the timeline.";
        return RedirectToAction(nameof(Details), new { id = form.Id });
    }

    [HttpPost]
    public async Task<IActionResult> Reassign(int id, int analyst)
    {
        var detail = await repository.GetCaseDetailAsync(id, Actor);
        if (detail is null) return NotFound();

        var result = await repository.ReassignCaseAsync(Actor, id, analyst);
        if (!result.Ok)
        {
            TempData["Error"] = ResultMessages.For(result.Code);
            return RedirectToAction(nameof(Details), new { id });
        }

        TempData["Success"] = "Case reassigned.";
        return RedirectToAction(nameof(Details), new { id });
    }

    [HttpPost]
    public async Task<IActionResult> ChangeStatus(ChangeCaseStatusForm form)
    {
        var detail = await repository.GetCaseDetailAsync(form.Id, Actor);
        if (detail is null) return NotFound();
        bool complete = form.Status is "Cleared" or "Closed";
        if (complete && (form.Resolution?.Trim().Length ?? 0) < 20)
            ModelState.AddModelError(string.Empty, "A resolution of at least 20 characters is required when clearing or closing a case.");
        if (!ModelState.IsValid) return View("Details", detail);

        var result = await repository.ChangeCaseStatusAsync(Actor, form.Id, form.Status, form.Resolution?.Trim());
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return View("Details", detail);
        }

        TempData["Success"] = "Case status updated.";
        return RedirectToAction(nameof(Details), new { id = form.Id });
    }

    [HttpPost]
    public async Task<IActionResult> FreezeAccount(int id, string account, string? reason)
    {
        var detail = await repository.GetCaseDetailAsync(id, Actor);
        if (detail is null) return NotFound();
        var accountId = await repository.GetAccountIdByNumberAsync(account);
        if (accountId is null)
        {
            TempData["Error"] = "Select a valid account linked to this case.";
            return RedirectToAction(nameof(Details), new { id });
        }

        var result = await repository.FreezeCaseAccountAsync(Actor, id, accountId.Value, reason?.Trim() ?? "");
        if (!result.Ok)
            TempData["Error"] = ResultMessages.For(result.Code);
        else
            TempData["Success"] = $"Froze account {account}.";
        return RedirectToAction(nameof(Details), new { id });
    }
}
