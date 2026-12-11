namespace Transactra.Web.Models.Reports;

public record BalanceSummaryRow(string AccountType, string Owner, int Count, decimal Total);
