namespace Transactra.Web.Models.Reports;

public record ReconciliationRunRow(int Id, DateTime When, string RunBy, string Status, int Accounts, int Transfers,
    List<ReconciliationExceptionRow> Exceptions);
