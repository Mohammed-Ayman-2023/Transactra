namespace Transactra.Web.Models.Reports;

public record ReportFilter(DateOnly? From, DateOnly? To, string? Report);
