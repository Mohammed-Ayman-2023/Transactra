using Transactra.Web.Models.Onboarding;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.SampleData;
public class OnboardingSamples
{
    public List<ApplicationStatusViewModel> Applications {get;set;}=[];
    public static OnboardingSamples Create()
    {
        var samples=new OnboardingSamples();
        foreach(var (id,name,status) in new (int,string,string)[]{
            (1,"Mona Hassan Shaker","Approved"),(2,"Omar Nabil Farid","Approved"),(3,"Salma Adel Zaki","Approved"),
            (35,"Dalia Rashad Selim","Submitted"),(36,"Hani Adel Mansour","UnderReview"),(37,"Mostafa Maher Selim","Returned"),
            (52,"Lina Farid","Submitted"),(53,"Tamer Amin","Submitted"),(54,"Yasmin Zaki","UnderReview"),
            (55,"Sara Adel","Submitted"),(56,"Tarek Sami","Submitted"),(57,"Rana Khalil","UnderReview")})
        {
            var submitted=Display.Now.AddDays(-3).AddHours(id);
            var app=new ApplicationStatusViewModel {Id=id,UserId=id+8,Status=status,Submitted=submitted,
                Reviewer=status=="Submitted"?null:2, TierId=status=="Approved"?2:null,RiskLevel=status=="Approved"?"Low":null,
                Reason=status=="Returned"?"Please add fictional proof of address.":null,
                Form=new(){FullName=name,City="Cairo",DateOfBirth=new(1998,4,12),Phone=$"0100000{id:0000}",IdentityRef=$"9999999999{id:0000}",
                Documents=[new(){DocumentType="NationalID",ReferenceNumber=$"DEMO-ID-{id}",IssueDate=Display.Today.AddYears(-1),ExpiryDate=Display.Today.AddYears(2)}]}};
            app.Timeline.Add(new("Submitted",submitted));
            if(status!="Submitted") app.Timeline.Add(new("Under review",submitted.AddHours(1)));
            if(status is "Approved" or "Returned") app.Timeline.Add(new(status,submitted.AddHours(2)));
            if(id==36) app.Screening.Add(new(1,"PossibleMatch","Hani Adel Mansour","Mock Sanctions List A","Exact normalized name"));
            samples.Applications.Add(app);
        }
        return samples;
    }
}
