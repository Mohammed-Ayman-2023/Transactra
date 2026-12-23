using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Onboarding;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Customer)]
public sealed class ApplicationController(Db db) : ScreenController
{
    private readonly OnboardingRepository repository = new(db);
    private int Actor => User.GetUserId();
    private static bool Eligible(ApplicationStatusViewModel? app) =>
        app == null || app.Status == "Rejected" && app.Timeline.Last().When <= DateTime.UtcNow.AddDays(-30);

    public async Task<IActionResult> Index() => View(await repository.GetAsync(Actor));

    public async Task<IActionResult> Apply() => Eligible(await repository.GetAsync(Actor))
        ? View("Form", new ApplicationForm()) : RedirectToAction(nameof(Index));

    public async Task<IActionResult> Edit()
    {
        var app = await repository.GetAsync(Actor);
        if (app?.Status != "Returned") return RedirectToAction(nameof(Index));
        app.Form.Revision = app.Revision;
        return View("Form", app.Form);
    }

    [HttpPost] public Task<IActionResult> Apply(ApplicationForm form) => Submit(form, false);
    [HttpPost] public Task<IActionResult> Edit(ApplicationForm form) => Submit(form, true);

    private async Task<IActionResult> Submit(ApplicationForm form, bool edit)
    {
        var current = await repository.GetAsync(Actor);
        if (edit && (current?.Status != "Returned" || current.Revision != form.Revision))
            return Conflict("Reload your application status.");
        if (ModelState.IsValid)
        {
            var result = await repository.SaveAsync(Actor, edit ? current!.Id : null, form);
            if (result.Ok)
            {
                Success("Your application was submitted.");
                return RedirectToAction(nameof(Index));
            }
            ModelState.AddModelError("", ResultMessages.For(result.Code));
        }

        if (form.Documents.Count == 0) form.Documents.Add(new());
        return View("Form", form);
    }
}
