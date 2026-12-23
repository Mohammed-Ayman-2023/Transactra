namespace Transactra.Web.Models.Reports;

public record ReportPage(ReportFilter Filter, IReadOnlyDictionary<string, string> Tabs, ReportTable Table);
public record ReportTable(string Title, string[] Headers, List<ReportLine> Lines, string? Summary = null);
public record ReportLine(string Label, decimal ChartValue, params object?[] Cells);
public record ReportTransfer(string Reference, DateTime When, string Type, string Status, string? RejectionCode,
    string Source, string Destination, decimal Amount);
