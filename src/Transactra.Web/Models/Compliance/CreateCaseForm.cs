using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class CreateCaseForm
{
    public int AlertId { get; set; }
    [Required, StringLength(100, MinimumLength = 4)] public string Title { get; set; } = "";
}
