using System.Text.Json;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.SampleData;

public sealed partial class ReportsSamples
{
    public static readonly string[] AccountNumbers = ["100000000001", "100000000002", "100000000003"];
    public List<ReconciliationRunRow> Runs { get; set; } = [];
    public List<AuditRow> Audit { get; set; } = [];

    public List<StatementRow> Statement(string account)
    {
        decimal balance = 0;
        var rows = new List<StatementRow>();
        foreach (var transfer in Transfers.Where(t => t.Status == "Completed" && (t.Source == account || t.Destination == account))
                     .OrderBy(t => t.When).ThenBy(t => t.Reference, StringComparer.Ordinal))
        {
            bool credit = transfer.Destination == account;
            balance += credit ? transfer.Amount : -transfer.Amount;
            rows.Add(new(transfer.When, transfer.Reference, credit ? "Credit" : "Debit", transfer.Amount, balance));
        }
        return rows;
    }

    private void AddOversight()
    {
        var now = Display.Now;
        Runs.AddRange([
            new(1, now.AddDays(-12), "Nadia Samir", "Pass", 65, 57, []),
            new(2, now.AddDays(-7), "Laila Mostafa", "Exceptions", 65, 62,
                [new("BalanceMismatch", AccountNumbers[1], null, 4500, 4490)]),
            new(3, now.AddDays(-2), "Nadia Samir", "Pass", 65, Transfers.Count, [])
        ]);
        Audit.AddRange([
            new(now.AddHours(-1), "Nadia Samir", "UserCreated", "User", "Omar Fathy", "Success", "{\"roles\":[\"OperationsOfficer\"]}"),
            new(now.AddHours(-2), "Aya Nabil", "CaseOpened", "Case", $"CASE-{now.Year}-0001", "Success", "{\"priority\":\"High\"}"),
            new(now.AddHours(-3), "Kareem Anwar", "CaseUpdated", "Case", $"CASE-{now.Year}-0002", "Denied", "{\"reason\":\"Assigned analyst required\"}"),
            new(now.AddHours(-5), "Omar Fathy", "ApplicationDecided", "Application", "APP-000012", "Success", "{\"decision\":\"Approved\"}"),
            new(now.AddHours(-8), "Aya Nabil", "CaseNoteAdded", "Case", $"CASE-{now.Year}-0001", "Success", "{\"source\":\"demo\"}")
        ]);
    }

    public void RecordAudit(string actor, string action, string type, string entity, object details) =>
        Audit.Add(new(Display.Now, actor, action, type, entity, "Success", JsonSerializer.Serialize(details)));
}
