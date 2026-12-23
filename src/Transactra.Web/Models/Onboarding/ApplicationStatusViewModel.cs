namespace Transactra.Web.Models.Onboarding;
public class ApplicationStatusViewModel
{
    public int Id {get;set;}
    public int UserId {get;set;}
    public string Reference => $"APP-{Id:000000}";
    public string Status {get;set;}="Submitted";
    public int Revision {get;set;}=1;
    public DateTime Submitted {get;set;}
    public int? Reviewer {get;set;}
    public List<ScreeningResultRow> Screening {get;set;}=[];
    public string? Reason {get;set;}
    public string? RiskLevel {get;set;}
    public int? TierId {get;set;}
    public ApplicationForm Form {get;set;}=new();
    public List<TimelineStep> Timeline {get;set;}=[];
}
public record TimelineStep(string Status,DateTime When);
