using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Authorization;
using Transactra.Web.Models.Accounts;
using Transactra.Web.Infrastructure;
using Transactra.Web.SampleData;
namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator")]
public class TiersController : DemoController
{
    private IActionResult TierPage()
    {
        var data = Samples(AccountsSamples.Create);
        return View("Index", new TiersViewModel(data.Tiers, data.Customers(Samples(OnboardingSamples.Create)).Where(c => c.Status == "Active").ToList()));
    }
    public IActionResult Index() => TierPage();
    [HttpPost]
    public IActionResult Edit(TierEditForm form)
    {
        var data = Samples(AccountsSamples.Create);
        if (form.Single > form.Daily || form.Single != decimal.Round(form.Single, 2) || form.Daily != decimal.Round(form.Daily, 2))
            ProblemWith("Use two decimal places or fewer and a single limit no higher than the daily limit.");
        if (data.Tiers.Any(t => t.Id < form.TierId && (t.Single > form.Single || t.Daily > form.Daily) ||
            t.Id > form.TierId && (t.Single < form.Single || t.Daily < form.Daily))) ProblemWith("Limits must increase or stay equal across tiers.");
        if (!ModelState.IsValid) return TierPage();
        data.Tiers[form.TierId - 1] = new(form.TierId, form.Single, form.Daily); Save(data);
        Success($"Updated Tier {form.TierId} limits."); return RedirectToAction("Index");
    }
    [HttpPost]
    public IActionResult ChangeCustomerTier(ChangeCustomerTierForm form)
    {
        var data = Samples(OnboardingSamples.Create);
        var a = data.Applications.Find(a => a.Id == form.CustomerId && a.Status == "Approved");
        if (a == null || a.RiskLevel == "High" && form.TierId != 1) ProblemWith("Choose an active customer. High risk must stay on Tier 1.");
        if (!ModelState.IsValid) return TierPage();
        a!.TierId = form.TierId; Save(data); Success($"{a.Form.FullName} moved to Tier {form.TierId}."); return RedirectToAction("Index");
    }
}
