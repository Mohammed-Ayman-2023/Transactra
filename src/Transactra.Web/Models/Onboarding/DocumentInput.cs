using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Onboarding;
public class DocumentInput : IValidatableObject
{
    [Required, RegularExpression("NationalID|Passport|ProofOfAddress")] public string DocumentType {get;set;} = "NationalID";
    [Required,StringLength(30)] public string ReferenceNumber {get;set;} = "";
    [Required] public DateOnly? IssueDate {get;set;}
    [Required] public DateOnly? ExpiryDate {get;set;}
    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if(IssueDate > Display.Today || ExpiryDate <= Display.Today || ExpiryDate <= IssueDate)
            yield return new ValidationResult("Use a document already issued and valid beyond today.");
    }
}
