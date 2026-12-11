using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class CloseAlertForm
{
    public int Id { get; set; }
    [Required, StringLength(500, MinimumLength = 10)] public string Reason { get; set; } = "";
}
