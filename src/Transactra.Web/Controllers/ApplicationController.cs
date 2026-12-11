using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Onboarding;
using Transactra.Web.SampleData;
namespace Transactra.Web.Controllers;

[Authorize(Roles = "Customer")]
public class ApplicationController : DemoController
{
    private OnboardingSamples Data => Samples(OnboardingSamples.Create);
    private ApplicationStatusViewModel? Mine(OnboardingSamples data) => data.Applications.LastOrDefault(a => a.UserId == Actor);
    private static bool Eligible(ApplicationStatusViewModel? app) => app == null || app.Status == "Rejected" && app.Timeline.Last().When <= Display.Now.AddDays(-30);
    public IActionResult Index() => View(Mine(Data));
    public IActionResult Apply() => Eligible(Mine(Data)) ? View("Form", new ApplicationForm()) : RedirectToAction("Index");
    public IActionResult Edit()
    {
        var app = Mine(Data);
        if (app?.Status != "Returned") return RedirectToAction("Index");
        app.Form.Revision = app.Revision;
        return View("Form", app.Form);
    }
    [HttpPost] public IActionResult Apply(ApplicationForm form) => Submit(form, false);
    [HttpPost] public IActionResult Edit(ApplicationForm form) => Submit(form, true);
    private IActionResult Submit(ApplicationForm form, bool edit)
    {
        var data = Data;
        var app = Mine(data);
        if (edit ? app?.Status != "Returned" || app.Revision != form.Revision : !Eligible(app)) return Conflict("Reload your application status.");
        if (data.Applications.Any(a => a.UserId != Actor && a.Form.IdentityRef == form.IdentityRef)) ProblemWith("This fictional identity reference is already in use.");
        if (!ModelState.IsValid)
        {
            if (form.Documents.Count == 0) form.Documents.Add(new());
            return View("Form", form);
        }
        if (!edit) { app = new() { Id = data.Applications.Max(a => a.Id) + 1, UserId = Actor }; data.Applications.Add(app); }
        else app!.Revision++;
        app!.Status = "Submitted"; app.Submitted = Display.Now; app.Form = form; app.Reason = null; app.Reviewer = null;
        app.Timeline.Add(new($"Submitted · revision {app.Revision}", app.Submitted)); Save(data);
        Success($"Application {app.Reference} submitted."); return RedirectToAction("Index");
    }
}
