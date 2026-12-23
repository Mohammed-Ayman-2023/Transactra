using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Onboarding;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Staff)]   // read: all staff (SRS 2.3.1); every change below: operations only
public sealed class OnboardingController(Db db) : ScreenController
{
    private readonly OnboardingRepository repository = new(db);
    private int Actor => User.GetUserId();
    private bool Assigned(ApplicationStatusViewModel? app) => app?.Status == "UnderReview" && app.Reviewer == Actor;

    public async Task<IActionResult> Queue(QueueFilter filter)
    {
        ViewBag.Filter = filter;
        return View((await repository.QueueAsync(Actor)).Where(row =>
        {
            var app = row.Application;
            var submitted = DateOnly.FromDateTime(app.Submitted);
            return (filter.Status == null || filter.Status == app.Status)
                && (!filter.Mine || app.Reviewer == Actor)
                && (filter.From == null || submitted >= filter.From)
                && (filter.To == null || submitted <= filter.To);
        }).ToList());
    }

    private IActionResult Detail(ApplicationStatusViewModel app)
    {
        var dob = app.Form.DateOfBirth!.Value;
        var age = Display.Today.Year - dob.Year;
        return View("Details", new ApplicationDetailViewModel(app, age - (dob.AddYears(age) > Display.Today ? 1 : 0)));
    }

    public async Task<IActionResult> Details(int id) =>
        await repository.GetAsync(Actor, id, true) is { } app ? Detail(app) : NotFound();

    [Authorize(Roles = Roles.OperationsOfficer)]
    [HttpPost] public async Task<IActionResult> Review(int id) =>
        Reviewed(id, await repository.ReviewAsync(Actor, id), "Application assigned for review.");

    [Authorize(Roles = Roles.OperationsOfficer)]
    [HttpPost] public async Task<IActionResult> RunScreening(int id) =>
        Reviewed(id, await repository.ScreenAsync(Actor, id), "Screening results saved.");

    [Authorize(Roles = Roles.OperationsOfficer)]
    [HttpPost]
    public async Task<IActionResult> Disposition(DispositionForm form)
    {
        var app = await repository.GetAsync(Actor, form.Id, true);
        if (app == null) return NotFound();
        if (!Assigned(app) || app.Revision != form.Revision ||
            !app.Screening.Any(s => s.ScreeningId == form.ScreeningId && s.Revision == app.Revision))
            return Conflict("Reload the application.");
        return ModelState.IsValid
            ? Reviewed(form.Id, await repository.DispositionAsync(Actor, form), "Match disposition saved.")
            : Detail(app);
    }

    [Authorize(Roles = Roles.OperationsOfficer)]
    public async Task<IActionResult> Decide(int id)
    {
        var app = await repository.GetAsync(Actor, id, true);
        if (app == null) return NotFound();
        if (!Assigned(app)) return RedirectToAction(nameof(Details), new { id });
        ViewBag.App = app;
        return View(new DecisionForm { Id = id, Revision = app.Revision });
    }

    [Authorize(Roles = Roles.OperationsOfficer)]
    [HttpPost]
    public async Task<IActionResult> Decide(int id, DecisionForm form)
    {
        var app = await repository.GetAsync(Actor, id, true);
        if (app == null) return NotFound();
        if (!Assigned(app) || form.Revision != app.Revision) return Conflict("Reload the application.");
        if (ModelState.IsValid)
        {
            var result = await repository.DecideAsync(Actor, id, form);
            if (result.Ok)
            {
                Success("Application decision saved.");
                return RedirectToAction(nameof(Queue));
            }
            ModelState.AddModelError("", ResultMessages.For(result.Code));
        }
        ViewBag.App = app;
        return View(form);
    }

    private IActionResult Reviewed(int id, ProcResult result, string message)
    {
        if (result.Ok) Success(message);
        else ErrorFor(result.Code);
        return RedirectToAction(nameof(Details), new { id });
    }
}
