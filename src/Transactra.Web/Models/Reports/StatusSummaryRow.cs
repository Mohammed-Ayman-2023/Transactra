namespace Transactra.Web.Models.Reports;

public record StatusSummaryRow(string Type, string Status, string? RejectionCode, int Count, decimal Value);
