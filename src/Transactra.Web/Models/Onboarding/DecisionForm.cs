using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Onboarding;
public class DecisionForm
{
    public int Id {get;set;}
    public int Revision {get;set;}
    [Required,RegularExpression("Approve|Return|Reject")] public string Decision {get;set;}="";
    [RegularExpression("Low|Medium|High")] public string? RiskLevel {get;set;}
    [Range(1,3)] public int? TierId {get;set;}
    [Required,StringLength(500,MinimumLength=10)] public string Reason {get;set;}="";
}
