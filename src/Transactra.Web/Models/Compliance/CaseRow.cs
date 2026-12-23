using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class CaseRow
{
    public int Id { get; init; }
    public string Number { get; init; } = "";
    public string Title { get; init; } = "";
    public string Status { get; set; } = "Open";
    public string Priority { get; init; } = "";
    public int Assignee { get; set; }
    public DateTime Opened { get; init; }
    public string? Resolution { get; set; }
    public List<CaseNoteRow> Notes { get; init; } = [];
    public bool Finished => Status is "Cleared" or "Closed";
}
