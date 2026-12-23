using System.Data;
using MySqlConnector;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.Data;

public sealed class ReportsRepository(Db db)
{
    public async Task<DashboardViewModel> GetDashboardAsync()
    {
        var today = Transactra.Web.Infrastructure.Display.Today; // the database stores Egypt local time
        var from = today.AddDays(-29);
        var trend = await GetDailyVolumeAsync(from, today);

        var kpis = (await db.QueryAsync("CALL usp_GetDashboardTotals(@Today)", r => (
                Transfers: r.GetInt32(0),
                Value: r.GetDecimal(1),
                Waiting: r.GetInt32(2),
                Alerts: r.GetInt32(3),
                OpenCases: r.GetInt32(4),
                LastRecon: r.IsDBNull(5) ? "None" : r.GetString(5)),
            Param("@Today", MySqlDbType.Date, today.ToDateTime(TimeOnly.MinValue)))).Single();

        return new DashboardViewModel(kpis.Transfers, kpis.Value, kpis.Waiting, kpis.Alerts, kpis.OpenCases, kpis.LastRecon, trend);
    }

    public async Task<List<DailyVolumeRow>> GetDailyVolumeAsync(DateOnly from, DateOnly to)
    {
        var rows = await db.QueryAsync("""
            SELECT `day`, transfers, valueEGP
            FROM vw_DailyTransferVolume
            WHERE `day` >= @From AND `day` <= @To
            ORDER BY `day`;
            """, r => (Date: DateOnly.FromDateTime(r.GetDateTime(0)), Count: r.GetInt32(1), Value: r.GetDecimal(2)),
            Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

        var map = rows.ToDictionary(x => x.Date);
        var result = new List<DailyVolumeRow>();
        for (var d = from; d <= to; d = d.AddDays(1))
        {
            result.Add(map.TryGetValue(d, out var v) ? new(d, v.Count, v.Value) : new(d, 0, 0m));
        }
        return result;
    }

    public Task<List<StatusSummaryRow>> GetTransferStatusSummaryAsync(DateOnly from, DateOnly to) =>
        db.QueryAsync("""
            SELECT transferType, status, rejectionCode, CAST(SUM(transfers) AS SIGNED) AS cnt, SUM(valueEGP) AS val
            FROM vw_TransferStatusSummary
            WHERE `day` >= @From AND `day` <= @To
            GROUP BY transferType, status, rejectionCode
            ORDER BY cnt DESC, transferType, status;
            """, r => new StatusSummaryRow(
            r.GetString(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2), r.GetInt32(3), r.GetDecimal(4)),
            Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

    public async Task<(List<AlertsByRuleRow> Rows, decimal? AlertsPer100)> GetAlertsByRuleAsync(DateOnly from, DateOnly to)
    {
        var rows = await db.QueryAsync("""
            SELECT ruleName, status, CAST(SUM(alerts) AS SIGNED) AS cnt
            FROM vw_AlertsByRule
            WHERE `day` >= @From AND `day` <= @To
            GROUP BY ruleName, status
            ORDER BY ruleName, status;
            """, r => new AlertsByRuleRow(r.GetString(0), r.GetString(1), r.GetInt32(2)),
            Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

        var totalAlerts = rows.Sum(x => x.Count);
        var postedObj = await db.ScalarAsync("CALL usp_CountCompletedInternalTransfers(@From, @To)",
            Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));
        var posted = postedObj is null ? 0 : Convert.ToInt32(postedObj);
        decimal? rate = posted == 0 ? null : Math.Round(totalAlerts * 100m / posted, 2);
        return (rows, rate);
    }

    public Task<List<CaseSummaryRow>> GetCaseSummaryAsync(DateOnly from, DateOnly to) =>
        db.QueryAsync("""
            SELECT status, analyst, CAST(SUM(cases) AS SIGNED) AS cnt,
                   CAST(SUM(resolvedHours) / (24.0 * NULLIF(SUM(resolvedCases), 0)) AS DECIMAL(18,4)) AS avgDays
            FROM vw_CaseSummary
            WHERE `day` >= @From AND `day` <= @To
            GROUP BY status, analyst
            ORDER BY status, analyst;
            """, r => new CaseSummaryRow(
            r.GetString(0), r.GetString(1), r.GetInt32(2), r.IsDBNull(3) ? null : r.GetDecimal(3)),
            Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

    public Task<List<BalanceSummaryRow>> GetBalanceSummaryAsync() =>
        db.QueryAsync("""
            SELECT accountType, ownerGroup, accounts, balanceEGP
            FROM vw_BalanceSummary
            ORDER BY accountType, ownerGroup;
            """, r => new BalanceSummaryRow(r.GetString(0), r.GetString(1), r.GetInt32(2), r.GetDecimal(3)));

    public Task<List<ApplicationSummaryRow>> GetApplicationSummaryAsync(DateOnly from, DateOnly to) =>
        db.QueryAsync("""
            SELECT status, CAST(SUM(applications) AS SIGNED) AS cnt,
                   CAST(SUM(decisionMinutes) / (60.0 * NULLIF(SUM(decidedApplications), 0)) AS DECIMAL(18,4)) AS avgHrs
            FROM vw_ApplicationSummary
            WHERE `day` >= @From AND `day` <= @To
            GROUP BY status
            ORDER BY status;
            """, r => new ApplicationSummaryRow(
            r.GetString(0), r.GetInt32(1), r.IsDBNull(2) ? null : r.GetDecimal(2)),
            Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

    public async Task<ReconciliationRunRow?> GetLatestReconciliationAsync()
    {
        var rows = await db.QueryAsync("""
            SELECT runId, startedAt, runBy, status, accountsChecked, transfersChecked, exceptionsFound
            FROM vw_LatestReconciliation;
            """, r => new ReconciliationRunRow(
            r.GetInt32(0), r.GetDateTime(1), r.GetString(2), r.GetString(3),
            r.GetInt32(4), r.GetInt32(5), []));
        if (rows.Count == 0) return null;
        var run = rows[0];
        var ex = await GetReconciliationExceptionsAsync(run.Id);
        return run with { Exceptions = ex };
    }

    public async Task<List<ReconciliationRunRow>> GetReconciliationRunsAsync() =>
        await db.QueryAsync("CALL usp_ListReconciliationRuns()", r => new ReconciliationRunRow(
            r.GetInt32(0), r.GetDateTime(1), r.GetString(2), r.GetString(3),
            r.GetInt32(4), r.GetInt32(5), []));

    public async Task<ReconciliationRunRow?> GetReconciliationRunAsync(int runId)
    {
        var rows = await db.QueryAsync("CALL usp_GetReconciliationRun(@RunId)", r => new ReconciliationRunRow(
            r.GetInt32(0), r.GetDateTime(1), r.GetString(2), r.GetString(3),
            r.GetInt32(4), r.GetInt32(5), []),
            Param("@RunId", MySqlDbType.Int32, runId));
        if (rows.Count == 0) return null;
        var ex = await GetReconciliationExceptionsAsync(runId);
        return rows[0] with { Exceptions = ex };
    }

    public Task<List<ReconciliationExceptionRow>> GetReconciliationExceptionsAsync(int runId) =>
        db.QueryAsync("CALL usp_ListReconciliationExceptions(@RunId)", r => new ReconciliationExceptionRow(
            r.GetString(0), r.IsDBNull(1) ? null : r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2),
            r.IsDBNull(3) ? null : r.GetDecimal(3), r.IsDBNull(4) ? null : r.GetDecimal(4)),
            Param("@RunId", MySqlDbType.Int32, runId));

    public Task<ProcResult> RunReconciliationAsync(int actorUserId) =>
        db.ExecProcAsync("usp_RunReconciliation",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            new MySqlParameter("@RunId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public Task<List<string>> GetAccountNumbersAsync() =>
        db.QueryAsync("CALL usp_ListOversightAccounts()", r => r.GetString(0));

    public async Task<int?> GetAccountIdByNumberAsync(string accountNumber)
    {
        var obj = await db.ScalarAsync("CALL usp_FindOversightAccount(@Number)",
            Param("@Number", MySqlDbType.VarChar, accountNumber, 12));
        return obj is null ? null : Convert.ToInt32(obj);
    }

    public async Task<decimal?> GetBalanceAsOfAsync(int actorUserId, int accountId, DateOnly asOf)
    {
        var bal = new MySqlParameter("@Balance", MySqlDbType.Decimal) { Precision = 18, Scale = 2, Direction = ParameterDirection.Output };
        var res = await db.ExecProcAsync("usp_GetBalanceAsOf",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@AccountId", MySqlDbType.Int32, accountId),
            Param("@AsOf", MySqlDbType.Date, asOf.ToDateTime(TimeOnly.MinValue)),
            bal);
        return res.Ok && res.Outputs["@Balance"] is decimal d ? d : null;
    }

    public async Task<AccountStatement?> GetStatementAsync(int actorUserId, int accountId, DateOnly from, DateOnly to)
    {
        await using var conn = await db.OpenAsync();
        await using var cmd = new MySqlCommand("CALL usp_GetStatement(@ActorUserId, @AccountId, @From, @To)", conn);
        cmd.Parameters.Add(Param("@ActorUserId", MySqlDbType.Int32, actorUserId));
        cmd.Parameters.Add(Param("@AccountId", MySqlDbType.Int32, accountId));
        cmd.Parameters.Add(Param("@From", MySqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)));
        cmd.Parameters.Add(Param("@To", MySqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));
        await using var reader = await cmd.ExecuteReaderAsync();
        if (!await reader.ReadAsync()) return null;
        var openingBalance = reader.GetDecimal(4);
        var closingBalance = reader.GetDecimal(5);
        await reader.NextResultAsync();
        var rows = new List<StatementRow>();
        while (await reader.ReadAsync())
        {
            rows.Add(new StatementRow(
                reader.GetDateTime(0),
                reader.GetString(1),
                reader.GetString(3),
                reader.GetDecimal(4),
                reader.GetDecimal(5)));
        }
        return new AccountStatement(openingBalance, closingBalance, rows);
    }

    public Task<List<AuditRow>> SearchAuditAsync(int actorUserId, AuditFilter filter)
    {
        var actor = string.IsNullOrWhiteSpace(filter.Actor) ? null : filter.Actor;
        var entity = string.IsNullOrWhiteSpace(filter.Entity) ? null : filter.Entity;
        var action = string.IsNullOrWhiteSpace(filter.Action) ? null : filter.Action;
        var outcome = string.IsNullOrWhiteSpace(filter.Outcome) ? null : filter.Outcome;

        return db.QueryAsync("CALL usp_SearchAudit(@ActorUserId, @From, @To, @Actor, @Entity, @Action, @Outcome)", r => new AuditRow(
            r.GetDateTime(0), r.GetString(1), r.GetString(2), r.GetString(3),
            r.GetString(4), r.GetString(5), r.GetString(6)),
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@From", MySqlDbType.Date, filter.From?.ToDateTime(TimeOnly.MinValue)),
            Param("@To", MySqlDbType.Date, filter.To?.ToDateTime(TimeOnly.MinValue)),
            Param("@Actor", MySqlDbType.VarChar, actor, 100),
            Param("@Entity", MySqlDbType.VarChar, entity, 30),
            Param("@Action", MySqlDbType.VarChar, action, 40),
            Param("@Outcome", MySqlDbType.VarChar, outcome, 7));
    }

    private static MySqlParameter Param(string name, MySqlDbType type, object? value, int size = 0)
    {
        var p = size > 0 ? new MySqlParameter(name, type, size) : new MySqlParameter(name, type);
        p.Value = value ?? DBNull.Value;
        return p;
    }
}
