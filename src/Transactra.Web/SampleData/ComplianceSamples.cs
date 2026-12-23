using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;

namespace Transactra.Web.SampleData;

public sealed partial class ComplianceSamples
{
    public List<FraudRuleRow> Rules { get; set; } =
    [
        new(1, "LARGE_TRANSFER", "Large transfer", "Outgoing transfer meets the amount threshold.", "Medium", 60, null, 5000, true),
        new(2, "VELOCITY", "Transfer velocity", "One account sends several transfers within the window.", "Medium", 60, 4, null, true),
        new(3, "FAN_IN", "Fan-in activity", "One recipient receives transfers from several distinct senders.", "High", 60, 4, null, true),
        new(4, "NEW_ACCOUNT_LARGE", "New account large transfer", "A new account makes a large outgoing transfer.", "High", 10080, null, 8000, true),
        new(5, "ROUND_AMOUNTS", "Repeated round amounts", "Several outgoing transfers use round-thousand amounts.", "Low", 1440, 3, null, true)
    ];
    public List<AlertRow> Alerts { get; set; } = [];

    public static ComplianceSamples Create()
    {
        var data = new ComplianceSamples();
        var now = Display.Now;
        for (int id = 1; id <= 10; id++)
        {
            var rule = data.Rules[(id + 1) % data.Rules.Count];
            var created = now.AddHours(-8 * id);
            var account = id % 2 == 0 ? "100000000003" : "100000000002";
            var source = account.EndsWith('2') ? "100000000003" : "100000000002";
            var customer = id % 2 == 0 ? "Omar Nabil Farid" : "Mona Hassan Shaker";
            data.Alerts.Add(new AlertRow
            {
                Id = id, RuleId = rule.Id, Severity = rule.Severity, Created = created,
                Summary = rule.Description, Account = account, Customer = customer,
                Status = id >= 9 ? "Closed" : "New",
                Disposition = id >= 9 ? "FalsePositive" : null,
                Transfers = [new($"TRX-DEMO-{id:000}", created.AddMinutes(-5), source, account, 6200 + id * 150)]
            });
        }
        data.AddCases(now);
        return data;
    }
}
