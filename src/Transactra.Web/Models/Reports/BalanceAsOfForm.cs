namespace Transactra.Web.Models.Reports;

public record BalanceAsOfForm(string? Account, DateOnly? AsOf, DateOnly? From, DateOnly? To);
public record AccountHistoryPage(BalanceAsOfForm Filter, string[] Accounts, decimal? Balance, List<StatementRow> Rows);
