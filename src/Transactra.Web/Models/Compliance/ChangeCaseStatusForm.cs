using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class ChangeCaseStatusForm
{
    public int Id { get; set; }
    [Required, RegularExpression("Open|InReview|Escalated|Cleared|Closed")] public string Status { get; set; } = "";
    [StringLength(1000)] public string? Resolution { get; set; }
}
