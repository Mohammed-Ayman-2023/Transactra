using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Onboarding;
public record ScreeningResultRow(int Revision,string Outcome,string? ListedName=null,string? Source=null,string? MatchReason=null)
{
    public int ScreeningId {get;init;}
    public string? Disposition {get;set;}
    public string? Reason {get;set;}
}
