using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class AddNoteForm
{
    public int Id { get; set; }
    [Required, StringLength(1000)] public string Note { get; set; } = "";
}
