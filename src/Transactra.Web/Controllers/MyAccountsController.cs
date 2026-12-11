using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.SampleData;
namespace Transactra.Web.Controllers;
[Authorize(Roles="Customer")]
public class MyAccountsController : DemoController
{
    public IActionResult Index()
    {
        var onboarding=Samples(OnboardingSamples.Create);
        var application=onboarding.Applications.LastOrDefault(a=>a.UserId==Actor);
        if(application?.Status!="Approved") return RedirectToAction("Index","Application");
        var data=Samples(AccountsSamples.Create);
        return View(data.Profile(data.Customers(onboarding).Single(c=>c.Id==application.Id)));
    }
}
