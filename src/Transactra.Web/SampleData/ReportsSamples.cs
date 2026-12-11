using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.SampleData;

public sealed partial class ReportsSamples
{
    public List<ReportTransfer> Transfers { get; set; } = [];
    public static ReportsSamples Create()
    {
        var today = Display.Today;
        var data = new ReportsSamples();
        for (int day = 0; day < 30; day++)
        {
            for (int i = 0; i <= day % 5; i++)
            {
                var date = today.AddDays(-day);
                bool deposit = i == 0 && day % 3 == 0;
                var rejection = !deposit && (day + i) % 11 == 0 ? "INSUFFICIENT_FUNDS" : null;
                string source = deposit ? "100000000001" : i % 2 == 0 ? "100000000002" : "100000000003";
                string destination = source.EndsWith('3') ? "100000000002" : "100000000003";
                data.Transfers.Add(new($"TRX-{date:yyyyMMdd}-{i + 1:000000}", date.ToDateTime(new TimeOnly(0, i * 10)),
                    deposit ? "Deposit" : "Internal", rejection == null ? "Completed" : "Rejected",
                    rejection, source, destination, 200 + day * 42 + i * 125));
            }
        }
        data.AddOversight();
        return data;
    }

    public List<DailyVolumeRow> Daily(DateOnly from, DateOnly to) => Enumerable.Range(0, to.DayNumber - from.DayNumber + 1)
        .Select(day => from.AddDays(day)).GroupJoin(Transfers.Where(t => t.Status == "Completed"),
            day => day, t => DateOnly.FromDateTime(t.When), (day, group) => new DailyVolumeRow(day, group.Count(), group.Sum(t => t.Amount)))
        .ToList();
}
