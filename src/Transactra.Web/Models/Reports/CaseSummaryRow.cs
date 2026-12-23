namespace Transactra.Web.Models.Reports;

public record CaseSummaryRow(string Status, string Analyst, int Count, decimal? AverageDays);
