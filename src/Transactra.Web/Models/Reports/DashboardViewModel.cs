namespace Transactra.Web.Models.Reports;

public record DashboardViewModel(int Transfers, decimal Value, int Waiting, int Alerts, int OpenCases,
    string LastReconciliation, List<DailyVolumeRow> Trend);
