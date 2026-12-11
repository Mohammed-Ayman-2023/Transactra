using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Onboarding;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;
[Authorize(Roles="OperationsOfficer")]
public class OnboardingController : DemoController
{
    private OnboardingSamples Data => Samples(OnboardingSamples.Create);
    private static bool Pending(ApplicationStatusViewModel a) => a.Status is "Submitted" or "UnderReview";
    private bool Assigned(ApplicationStatusViewModel? a) => a?.Status=="UnderReview" && a.Reviewer==Actor;
    private static IEnumerable<ScreeningResultRow> Current(ApplicationStatusViewModel a) => a.Screening.Where(s=>s.Revision==a.Revision);
    private static void Screen(ApplicationStatusViewModel a)
    {
        if(Current(a).Any()) return;
        const string listed="Hani Adel Mansour";
        var tokens=a.Form.FullName.ToUpperInvariant().Split(' ',StringSplitOptions.RemoveEmptyEntries);
        bool match=tokens.Intersect(listed.ToUpperInvariant().Split(' ')).Count()>=2;
        a.Screening.Add(match ? new(a.Revision,"PossibleMatch",listed,"Mock Sanctions List A","Two shared name tokens") : new(a.Revision,"Clear"));
    }
    public IActionResult Queue(QueueFilter filter)
    {
        ViewBag.Filter=filter;
        var rows=Data.Applications.Where(a=>Pending(a) && (filter.Status==null || filter.Status==a.Status)
            && (!filter.Mine || a.Reviewer==Actor) && (filter.From==null || DateOnly.FromDateTime(a.Submitted)>=filter.From)
            && (filter.To==null || DateOnly.FromDateTime(a.Submitted)<=filter.To)).OrderBy(a=>a.Submitted);
        return View(rows.Select(a=>new QueueRow(a,Current(a).FirstOrDefault() is {} s ? s.Disposition??s.Outcome : "Not run")).ToList());
    }
    private IActionResult Detail(ApplicationStatusViewModel a)
    {
        var dob=a.Form.DateOfBirth!.Value;
        int years=Display.Today.Year-dob.Year;
        return View("Details",new ApplicationDetailViewModel(a,years-(dob.AddYears(years)>Display.Today?1:0)));
    }
    public IActionResult Details(int id) => Data.Applications.Find(a=>a.Id==id) is {} a ? Detail(a) : NotFound();
    [HttpPost] public IActionResult Review(int id)
    {
        var data=Data; var a=data.Applications.Find(a=>a.Id==id);
        if(a==null || !Pending(a)) return Conflict();
        a.Reviewer=Actor; a.Status="UnderReview"; a.Timeline.Add(new("Under review",Display.Now)); Save(data);
        return RedirectToAction("Details",new{id});
    }
    [HttpPost] public IActionResult RunScreening(int id)
    {
        var data=Data; var a=data.Applications.Find(a=>a.Id==id);
        if(a==null || !Assigned(a)) return Conflict();
        Screen(a); Save(data); return RedirectToAction("Details",new{id});
    }
    [HttpPost] public IActionResult Disposition(DispositionForm form)
    {
        var data=Data; var a=data.Applications.Find(a=>a.Id==form.Id);
        if(a==null || !Assigned(a) || form.Revision!=a.Revision) return Conflict();
        var s=Current(a).SingleOrDefault(s=>s.Outcome=="PossibleMatch" && s.Disposition==null);
        if(s==null) return Conflict("No open match.");
        if(!ModelState.IsValid) return Detail(a);
        s.Disposition=form.Disposition; s.Reason=form.Reason.Trim(); Save(data);
        return RedirectToAction("Details",new{id=a.Id});
    }
    public IActionResult Decide(int id)
    {
        var a=Data.Applications.Find(a=>a.Id==id);
        if(a==null) return NotFound();
        if(!Assigned(a)) return RedirectToAction("Details",new{id});
        ViewBag.App=a; return View(new DecisionForm{Id=id,Revision=a.Revision});
    }
    [HttpPost] public IActionResult Decide(int id,DecisionForm form)
    {
        var data=Data; var a=data.Applications.Find(a=>a.Id==id);
        if(a==null || !Assigned(a) || a.Revision!=form.Revision) return Conflict("Reload the application.");
        Screen(a); Save(data);
        if(Current(a).Any(s=>s.Outcome=="PossibleMatch" && s.Disposition==null)) ProblemWith("Resolve the open match first.");
        if(Current(a).Any(s=>s.Disposition=="TrueMatch") && form.Decision!="Reject") ProblemWith("A true match requires rejection.");
        if(form.Decision=="Approve" && (form.TierId==null || form.RiskLevel==null || form.RiskLevel=="High" && form.TierId!=1))
            ProblemWith("Choose a risk level and tier. High risk requires Tier 1.");
        if(form.Decision=="Approve" && !a.Form.Documents.Any(d=>(d.DocumentType is "Passport" or "NationalID") && d.ExpiryDate>Display.Today))
            ProblemWith("Approval requires an unexpired identity document.");
        if(!ModelState.IsValid){ViewBag.App=a;return View(form);}
        a.Status=form.Decision switch {"Approve"=>"Approved","Reject"=>"Rejected",_=>"Returned"};
        a.Reason=form.Reason.Trim(); a.RiskLevel=form.Decision=="Approve"?form.RiskLevel:null; a.TierId=form.Decision=="Approve"?form.TierId:null;
        a.Timeline.Add(new(a.Status,Display.Now)); Save(data); Success($"{a.Reference} is now {a.Status}.");
        return RedirectToAction("Queue");
    }
}
