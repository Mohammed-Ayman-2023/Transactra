using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Onboarding;
public class ApplicationForm : IValidatableObject
{
    [Required,StringLength(100,MinimumLength=2)] public string FullName {get;set;}="";
    [Required] public DateOnly? DateOfBirth {get;set;}
    [Required,RegularExpression(@"^01[0125][0-9]{8}$")] public string Phone {get;set;}="";
    [Required,StringLength(50)] public string City {get;set;}="";
    [Required,RegularExpression(@"^[0-9]{14}$")] public string IdentityRef {get;set;}="";
    public List<DocumentInput> Documents {get;set;}=[new()];
    public int Revision {get;set;}
    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if(DateOfBirth > Display.Today.AddYears(-18)) yield return new("Applicants must be at least 18.");
        if(!Documents.Any(d=>d.DocumentType is "NationalID" or "Passport")) yield return new("Include a national ID or passport.");
        if(Documents.Select(d=>d.DocumentType).Distinct().Count()!=Documents.Count) yield return new("Enter each document type once.");
    }
}
