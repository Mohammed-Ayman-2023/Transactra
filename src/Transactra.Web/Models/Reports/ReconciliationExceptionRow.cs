namespace Transactra.Web.Models.Reports;

public record ReconciliationExceptionRow(string Type, string? Account, string? Reference, decimal? Expected, decimal? Actual);
