using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class AlertRow
{
    public int Id { get; init; }
    public int RuleId { get; init; }
    public string Severity { get; init; } = "";
    public string Status { get; set; } = "New";
    public string Summary { get; init; } = "";
    public string Account { get; init; } = "";
    public string Customer { get; init; } = "";
    public DateTime Created { get; init; }
    public int? CaseId { get; set; }
    public string? Disposition { get; set; }
    public string? Reason { get; set; }
    public List<LinkedTransfer> Transfers { get; init; } = [];

    public int SeverityRank => Severity == "High" ? 3 : Severity == "Medium" ? 2 : 1;
}

public record LinkedTransfer(string Reference, DateTime When, string Source, string Destination, decimal Amount);
