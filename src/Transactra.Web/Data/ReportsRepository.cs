using System.Data;
using Microsoft.Data.SqlClient;
using Transactra.Web.Models.Reports;

namespace Transactra.Web.Data;

public sealed class ReportsRepository(Db db)
{
    public async Task<DashboardViewModel> GetDashboardAsync()
    {
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var from = today.AddDays(-29);
        var trend = await GetDailyVolumeAsync(from, today);

        var kpis = (await db.QueryAsync("""
            SELECT (SELECT COUNT(*) FROM dbo.transfers
                    WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
                      AND status IN ('Completed', 'Reversed')) AS transfersToday,
                   (SELECT COALESCE(SUM(amount), CAST(0 AS DECIMAL(18,2))) FROM dbo.transfers
                    WHERE completedAt >= @Today AND completedAt < DATEADD(day, 1, @Today)
                      AND status IN ('Completed', 'Reversed')) AS valueToday,
                   (SELECT COUNT(*) FROM dbo.kyc_applications
                    WHERE status IN ('Submitted', 'UnderReview')) AS waiting,
                   (SELECT COUNT(*) FROM dbo.alerts WHERE status = 'New') AS newAlerts,
                   (SELECT COUNT(*) FROM dbo.compliance_cases
                    WHERE status NOT IN ('Cleared', 'Closed')) AS openCases,
                   (SELECT TOP(1) status FROM dbo.vw_LatestReconciliation) AS lastRecon;
            """, r => (
                Transfers: r.GetInt32(0),
                Value: r.GetDecimal(1),
                Waiting: r.GetInt32(2),
                Alerts: r.GetInt32(3),
                OpenCases: r.GetInt32(4),
                LastRecon: r.IsDBNull(5) ? "None" : r.GetString(5)),
            Param("@Today", SqlDbType.Date, today.ToDateTime(TimeOnly.MinValue)))).Single();

        return new DashboardViewModel(kpis.Transfers, kpis.Value, kpis.Waiting, kpis.Alerts, kpis.OpenCases, kpis.LastRecon, trend);
    }

    public async Task<List<DailyVolumeRow>> GetDailyVolumeAsync(DateOnly from, DateOnly to)
    {
        var rows = await db.QueryAsync("""
            SELECT [day], transfers, valueEGP
            FROM dbo.vw_DailyTransferVolume
            WHERE [day] >= @From AND [day] <= @To
            ORDER BY [day];
            """, r => (Date: DateOnly.FromDateTime(r.GetDateTime(0)), Count: r.GetInt32(1), Value: r.GetDecimal(2)),
            Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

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
            SELECT transferType, status, rejectionCode, SUM(transfers) AS cnt, SUM(valueEGP) AS val
            FROM dbo.vw_TransferStatusSummary
            WHERE [day] >= @From AND [day] <= @To
            GROUP BY transferType, status, rejectionCode
            ORDER BY cnt DESC, transferType, status;
            """, r => new StatusSummaryRow(
            r.GetString(0), r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2), r.GetInt32(3), r.GetDecimal(4)),
            Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

    public async Task<(List<AlertsByRuleRow> Rows, decimal? AlertsPer100)> GetAlertsByRuleAsync(DateOnly from, DateOnly to)
    {
        var rows = await db.QueryAsync("""
            SELECT ruleName, status, SUM(alerts) AS cnt
            FROM dbo.vw_AlertsByRule
            WHERE [day] >= @From AND [day] <= @To
            GROUP BY ruleName, status
            ORDER BY ruleName, status;
            """, r => new AlertsByRuleRow(r.GetString(0), r.GetString(1), r.GetInt32(2)),
            Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

        var totalAlerts = rows.Sum(x => x.Count);
        var postedObj = await db.ScalarAsync("""
            SELECT COUNT(*) FROM dbo.transfers
            WHERE transferType = 'Internal' AND status = 'Completed'
              AND completedAt >= @From AND completedAt < DATEADD(day, 1, @To);
            """,
            Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));
        var posted = postedObj is int i ? i : 0;
        decimal? rate = posted == 0 ? null : Math.Round(totalAlerts * 100m / posted, 2);
        return (rows, rate);
    }

    public Task<List<CaseSummaryRow>> GetCaseSummaryAsync(DateOnly from, DateOnly to) =>
        db.QueryAsync("""
            SELECT status, analyst, SUM(cases) AS cnt, AVG(CAST(avgDaysToResolve AS DECIMAL(18,4))) AS avgDays
            FROM dbo.vw_CaseSummary
            WHERE [day] >= @From AND [day] <= @To
            GROUP BY status, analyst
            ORDER BY status, analyst;
            """, r => new CaseSummaryRow(
            r.GetString(0), r.GetString(1), r.GetInt32(2), r.IsDBNull(3) ? null : r.GetDecimal(3)),
            Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

    public Task<List<BalanceSummaryRow>> GetBalanceSummaryAsync() =>
        db.QueryAsync("""
            SELECT accountType, ownerGroup, accounts, balanceEGP
            FROM dbo.vw_BalanceSummary
            ORDER BY accountType, ownerGroup;
            """, r => new BalanceSummaryRow(r.GetString(0), r.GetString(1), r.GetInt32(2), r.GetDecimal(3)));

    public Task<List<ApplicationSummaryRow>> GetApplicationSummaryAsync(DateOnly from, DateOnly to) =>
        db.QueryAsync("""
            SELECT status, SUM(applications) AS cnt, AVG(CAST(avgDecisionHours AS DECIMAL(18,4))) AS avgHrs
            FROM dbo.vw_ApplicationSummary
            WHERE [day] >= @From AND [day] <= @To
            GROUP BY status
            ORDER BY status;
            """, r => new ApplicationSummaryRow(
            r.GetString(0), r.GetInt32(1), r.IsDBNull(2) ? null : r.GetDecimal(2)),
            Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));

    public async Task<ReconciliationRunRow?> GetLatestReconciliationAsync()
    {
        var rows = await db.QueryAsync("""
            SELECT runId, startedAt, runBy, status, accountsChecked, transfersChecked, exceptionsFound
            FROM dbo.vw_LatestReconciliation;
            """, r => new ReconciliationRunRow(
            r.GetInt32(0), r.GetDateTime(1), r.GetString(2), r.GetString(3),
            r.GetInt32(4), r.GetInt32(5), []));
        if (rows.Count == 0) return null;
        var run = rows[0];
        var ex = await GetReconciliationExceptionsAsync(run.Id);
        return run with { Exceptions = ex };
    }

    public async Task<List<ReconciliationRunRow>> GetReconciliationRunsAsync() =>
        await db.QueryAsync("""
            SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
            FROM dbo.reconciliation_runs r
            JOIN dbo.users u ON u.userId = r.runBy
            ORDER BY r.startedAt DESC, r.runId DESC;
            """, r => new ReconciliationRunRow(
            r.GetInt32(0), r.GetDateTime(1), r.GetString(2), r.GetString(3),
            r.GetInt32(4), r.GetInt32(5), []));

    public async Task<ReconciliationRunRow?> GetReconciliationRunAsync(int runId)
    {
        var rows = await db.QueryAsync("""
            SELECT r.runId, r.startedAt, u.displayName, r.status, r.accountsChecked, r.transfersChecked, r.exceptionsFound
            FROM dbo.reconciliation_runs r
            JOIN dbo.users u ON u.userId = r.runBy
            WHERE r.runId = @RunId;
            """, r => new ReconciliationRunRow(
            r.GetInt32(0), r.GetDateTime(1), r.GetString(2), r.GetString(3),
            r.GetInt32(4), r.GetInt32(5), []),
            Param("@RunId", SqlDbType.Int, runId));
        if (rows.Count == 0) return null;
        var ex = await GetReconciliationExceptionsAsync(runId);
        return rows[0] with { Exceptions = ex };
    }

    public Task<List<ReconciliationExceptionRow>> GetReconciliationExceptionsAsync(int runId) =>
        db.QueryAsync("""
            SELECT e.exceptionType, a.accountNumber, t.referenceNo, e.expectedValue, e.actualValue
            FROM dbo.reconciliation_exceptions e
            LEFT JOIN dbo.accounts a ON a.accountId = e.accountId
            LEFT JOIN dbo.transfers t ON t.transferId = e.transferId
            WHERE e.runId = @RunId
            ORDER BY e.exceptionId;
            """, r => new ReconciliationExceptionRow(
            r.GetString(0), r.IsDBNull(1) ? null : r.GetString(1), r.IsDBNull(2) ? null : r.GetString(2),
            r.IsDBNull(3) ? null : r.GetDecimal(3), r.IsDBNull(4) ? null : r.GetDecimal(4)),
            Param("@RunId", SqlDbType.Int, runId));

    public Task<ProcResult> RunReconciliationAsync(int actorUserId) =>
        db.ExecProcAsync("dbo.usp_RunReconciliation",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            new SqlParameter("@RunId", SqlDbType.Int) { Direction = ParameterDirection.Output });

    public Task<List<string>> GetAccountNumbersAsync() =>
        db.QueryAsync("SELECT accountNumber FROM dbo.accounts ORDER BY accountId;", r => r.GetString(0));

    public async Task<int?> GetAccountIdByNumberAsync(string accountNumber)
    {
        var obj = await db.ScalarAsync("SELECT accountId FROM dbo.accounts WHERE accountNumber = @Number;",
            Param("@Number", SqlDbType.Char, accountNumber, 12));
        return obj is int i ? i : null;
    }

    public async Task<decimal?> GetBalanceAsOfAsync(int actorUserId, int accountId, DateOnly asOf)
    {
        var bal = new SqlParameter("@Balance", SqlDbType.Decimal) { Precision = 18, Scale = 2, Direction = ParameterDirection.Output };
        var res = await db.ExecProcAsync("dbo.usp_GetBalanceAsOf",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@AccountId", SqlDbType.Int, accountId),
            Param("@AsOf", SqlDbType.Date, asOf.ToDateTime(TimeOnly.MinValue)),
            bal);
        return res.Ok && res.Outputs["@Balance"] is decimal d ? d : null;
    }

    public async Task<List<StatementRow>> GetStatementAsync(int actorUserId, int accountId, DateOnly from, DateOnly to)
    {
        await using var conn = await db.OpenAsync();
        await using var cmd = new SqlCommand("dbo.usp_GetStatement", conn) { CommandType = CommandType.StoredProcedure };
        cmd.Parameters.Add(Param("@ActorUserId", SqlDbType.Int, actorUserId));
        cmd.Parameters.Add(Param("@AccountId", SqlDbType.Int, accountId));
        cmd.Parameters.Add(Param("@From", SqlDbType.Date, from.ToDateTime(TimeOnly.MinValue)));
        cmd.Parameters.Add(Param("@To", SqlDbType.Date, to.ToDateTime(TimeOnly.MinValue)));
        await using var reader = await cmd.ExecuteReaderAsync();
        await reader.NextResultAsync(); // skip RS1 (opening/closing summary)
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
        return rows;
    }

    public Task<List<AuditRow>> SearchAuditAsync(bool isAdmin, AuditFilter filter)
    {
        var actor = string.IsNullOrWhiteSpace(filter.Actor) ? null : filter.Actor;
        var entity = string.IsNullOrWhiteSpace(filter.Entity) ? null : filter.Entity;
        var action = string.IsNullOrWhiteSpace(filter.Action) ? null : filter.Action;
        var outcome = string.IsNullOrWhiteSpace(filter.Outcome) ? null : filter.Outcome;

        return db.QueryAsync("""
            SELECT occurredAt, actorName, actionType, entityType, COALESCE(entityId, ''), outcome, COALESCE(details, '')
            FROM dbo.vw_AuditSearch
            WHERE (@IsAdmin = 1 OR entityType = 'Case')
              AND (@From IS NULL OR occurredAt >= @From)
              AND (@To IS NULL OR occurredAt < DATEADD(day, 1, @To))
              AND (@Actor IS NULL OR actorName = @Actor)
              AND (@Entity IS NULL OR entityType = @Entity)
              AND (@Action IS NULL OR actionType = @Action)
              AND (@Outcome IS NULL OR outcome = @Outcome)
            ORDER BY occurredAt DESC, auditId DESC;
            """, r => new AuditRow(
            r.GetDateTime(0), r.GetString(1), r.GetString(2), r.GetString(3),
            r.GetString(4), r.GetString(5), r.GetString(6)),
            Param("@IsAdmin", SqlDbType.Bit, isAdmin),
            Param("@From", SqlDbType.Date, filter.From?.ToDateTime(TimeOnly.MinValue)),
            Param("@To", SqlDbType.Date, filter.To?.ToDateTime(TimeOnly.MinValue)),
            Param("@Actor", SqlDbType.NVarChar, actor, 100),
            Param("@Entity", SqlDbType.VarChar, entity, 30),
            Param("@Action", SqlDbType.VarChar, action, 40),
            Param("@Outcome", SqlDbType.VarChar, outcome, 7));
    }

    private static SqlParameter Param(string name, SqlDbType type, object? value, int size = 0)
    {
        var p = size > 0 ? new SqlParameter(name, type, size) : new SqlParameter(name, type);
        p.Value = value ?? DBNull.Value;
        return p;
    }
}
