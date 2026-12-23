namespace Transactra.Web.Models.Reports;

public record DailyVolumeRow(DateOnly Date, int Count, decimal Value);
