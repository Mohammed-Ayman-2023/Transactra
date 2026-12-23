using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Onboarding;
public class DispositionForm
{
    public int Id {get;set;}
    [Range(1,int.MaxValue)] public int ScreeningId {get;set;}
    public int Revision {get;set;}
    [Required,RegularExpression("FalsePositive|TrueMatch")] public string Disposition {get;set;}="";
    [Required,StringLength(500,MinimumLength=10)] public string Reason {get;set;}="";
}
