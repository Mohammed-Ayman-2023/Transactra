using Transactra.Web.Models.Compliance;

namespace Transactra.Web.SampleData;

public sealed partial class ComplianceSamples
{
    public List<CaseRow> Cases { get; set; } = [];

    private void AddCases(DateTime now)
    {
        for (int id = 1; id <= 4; id++)
        {
            var alert = Alerts[id + 4];
            var opened = alert.Created.AddHours(1);
            var row = new CaseRow
            {
                Id = id, Number = $"CASE-{now.Year}-{id:0000}", Title = alert.Summary.TrimEnd('.'),
                Status = id == 4 ? "Cleared" : id == 3 ? "Escalated" : id == 2 ? "InReview" : "Open",
                Priority = alert.Severity, Assignee = id == 2 ? 6 : 5, Opened = opened,
                Resolution = id == 4 ? "The fictional transfer was expected and matched the case evidence." : null
            };
            row.Notes.Add(new(opened, "Aya Nabil", "AlertLinked", "Linked the originating alert."));
            row.Notes.Add(new(opened.AddMinutes(20), "Aya Nabil", "Note", "Reviewed the fictional transfer pattern and account history."));
            alert.CaseId = id;
            if (id < 4) alert.Status = "UnderReview";
            Cases.Add(row);
        }
    }
}
