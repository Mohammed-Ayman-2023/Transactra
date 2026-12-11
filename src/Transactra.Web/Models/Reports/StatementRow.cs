namespace Transactra.Web.Models.Reports;

public record StatementRow(DateTime When, string Reference, string Entry, decimal Amount, decimal BalanceAfter);
