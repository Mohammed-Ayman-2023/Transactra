using System.Data;
using Microsoft.Data.SqlClient;
using Transactra.Web.Models.Compliance;

namespace Transactra.Web.Data;

public sealed class ComplianceRepository(Db db)
{
    public Task<List<FraudRuleRow>> GetRulesAsync() => db.QueryAsync("EXEC dbo.usp_ListFraudRules;", r => new FraudRuleRow(
        r.GetByte(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4),
        r.GetInt32(5), r.IsDBNull(6) ? null : r.GetInt32(6), r.IsDBNull(7) ? null : r.GetDecimal(7), r.GetBoolean(8)));

    public async Task<Dictionary<int, int>> GetAlertCountsLast30DaysAsync()
    {
        var rows = await db.QueryAsync("EXEC dbo.usp_CountRecentAlertsByRule;", r => (RuleId: (int)r.GetByte(0), Count: r.GetInt32(1)));
        return rows.ToDictionary(x => x.RuleId, x => x.Count);
    }

    public Task<ProcResult> UpdateRuleAsync(int actorUserId, FraudRuleEditForm form)
    {
        var amt = new SqlParameter("@ThresholdAmount", SqlDbType.Decimal) { Precision = 18, Scale = 2, Value = (object?)form.ThresholdAmount ?? DBNull.Value };
        return db.ExecProcAsync("dbo.usp_UpdateFraudRule",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@RuleId", SqlDbType.TinyInt, (byte)form.Id),
            Param("@Severity", SqlDbType.VarChar, form.Severity, 6),
            Param("@WindowMinutes", SqlDbType.Int, form.WindowMinutes),
            Param("@ThresholdCount", SqlDbType.Int, form.ThresholdCount),
            amt,
            Param("@IsActive", SqlDbType.Bit, form.Active));
    }

    public Task<List<AlertRow>> GetAlertsAsync(AlertFilter filter)
    {
        var severity = string.IsNullOrWhiteSpace(filter.Severity) ? null : filter.Severity;
        var status = string.IsNullOrWhiteSpace(filter.Status) ? null : filter.Status;
        return db.QueryAsync("EXEC dbo.usp_ListComplianceAlerts @Severity = @Severity, @RuleId = @RuleId, @Status = @Status;", r => new AlertRow
            {
                Id = r.GetInt32(0), RuleId = r.GetByte(1), Severity = r.GetString(2), Status = r.GetString(3),
                Summary = r.GetString(4), Account = r.GetString(5), Customer = r.GetString(6),
                Created = r.GetDateTime(7), CaseId = r.IsDBNull(8) ? null : r.GetInt32(8),
                Disposition = r.IsDBNull(9) ? null : r.GetString(9)
            },
            Param("@Severity", SqlDbType.VarChar, severity, 6),
            Param("@RuleId", SqlDbType.TinyInt, filter.Rule.HasValue ? (byte)filter.Rule.Value : null),
            Param("@Status", SqlDbType.VarChar, status, 11));
    }

    public async Task<(AlertRow Alert, FraudRuleRow Rule, string? CaseNumber)?> GetAlertDetailAsync(int alertId)
    {
        var alertRows = await db.QueryAsync("EXEC dbo.usp_GetComplianceAlert @AlertId = @AlertId;", r => (
                Alert: new AlertRow
                {
                    Id = r.GetInt32(0), RuleId = r.GetByte(1), Severity = r.GetString(2), Status = r.GetString(3),
                    Summary = r.GetString(4), Account = r.GetString(5), Customer = r.GetString(6),
                    Created = r.GetDateTime(7), CaseId = r.IsDBNull(8) ? null : r.GetInt32(8),
                    Disposition = r.IsDBNull(9) ? null : r.GetString(9)
                },
                CaseNumber: r.IsDBNull(10) ? null : r.GetString(10),
                Rule: new FraudRuleRow(r.GetByte(1), r.GetString(11), r.GetString(12), r.GetString(13), r.GetString(14),
                    r.GetInt32(15), r.IsDBNull(16) ? null : r.GetInt32(16), r.IsDBNull(17) ? null : r.GetDecimal(17), r.GetBoolean(18))
            ), Param("@AlertId", SqlDbType.Int, alertId));

        if (alertRows.Count == 0) return null;
        var item = alertRows[0];

        var transfers = await db.QueryAsync("EXEC dbo.usp_ListAlertTransfers @AlertId = @AlertId;", r => new LinkedTransfer(r.GetString(0), r.GetDateTime(1), r.GetString(2), r.GetString(3), r.GetDecimal(4)),
            Param("@AlertId", SqlDbType.Int, alertId));
        item.Alert.Transfers.AddRange(transfers);
        return (item.Alert, item.Rule, item.CaseNumber);
    }

    public Task<ProcResult> DismissAlertAsync(int actorUserId, int alertId, string reason, string disposition = "FalsePositive") =>
        db.ExecProcAsync("dbo.usp_DismissAlert",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@AlertId", SqlDbType.Int, alertId),
            Param("@Disposition", SqlDbType.VarChar, disposition, 13),
            Param("@Reason", SqlDbType.NVarChar, reason, 500));

    public async Task<Dictionary<int, string>> GetActiveAnalystsAsync()
    {
        var rows = await db.QueryAsync("EXEC dbo.usp_ListCaseAnalysts;", r => (Id: r.GetInt32(0), Name: r.GetString(1)));
        return rows.ToDictionary(x => x.Id, x => x.Name);
    }

    public async Task<(List<CaseRow> Cases, Dictionary<int, int> AlertCounts)> GetCasesAsync()
    {
        var rows = await db.QueryAsync("EXEC dbo.usp_ListComplianceCases;", r => (
                Case: new CaseRow
                {
                    Id = r.GetInt32(0), Number = r.GetString(1), Title = r.GetString(2), Status = r.GetString(3),
                    Priority = r.GetString(4), Assignee = r.GetInt32(5), Opened = r.GetDateTime(6),
                    Resolution = r.IsDBNull(7) ? null : r.GetString(7)
                },
                Count: r.GetInt32(8)));
        return (rows.Select(x => x.Case).ToList(), rows.ToDictionary(x => x.Case.Id, x => x.Count));
    }

    public async Task<CaseDetailViewModel?> GetCaseDetailAsync(int caseId, int actorUserId)
    {
        var caseRows = await db.QueryAsync("EXEC dbo.usp_GetComplianceCase @CaseId = @CaseId;", r => new CaseRow
            {
                Id = r.GetInt32(0), Number = r.GetString(1), Title = r.GetString(2), Status = r.GetString(3),
                Priority = r.GetString(4), Assignee = r.GetInt32(5), Opened = r.GetDateTime(6),
                Resolution = r.IsDBNull(7) ? null : r.GetString(7)
            }, Param("@CaseId", SqlDbType.Int, caseId));

        if (caseRows.Count == 0) return null;
        var row = caseRows[0];

        var notes = await db.QueryAsync("EXEC dbo.usp_ListCaseNotes @CaseId = @CaseId;", r => new CaseNoteRow(r.GetDateTime(0), r.GetString(1), r.GetString(2), r.GetString(3)),
            Param("@CaseId", SqlDbType.Int, caseId));
        row.Notes.AddRange(notes);

        var alerts = await db.QueryAsync("EXEC dbo.usp_ListCaseAlerts @CaseId = @CaseId;", r => (
                Alert: new AlertRow
                {
                    Id = r.GetInt32(0), RuleId = r.GetByte(1), Severity = r.GetString(2), Status = r.GetString(3),
                    Summary = r.GetString(4), Account = r.GetString(5), Customer = r.GetString(6),
                    Created = r.GetDateTime(7), CaseId = r.IsDBNull(8) ? null : r.GetInt32(8),
                    Disposition = r.IsDBNull(9) ? null : r.GetString(9)
                },
                AccountStatus: r.GetString(10)),
            Param("@CaseId", SqlDbType.Int, caseId));

        var statuses = alerts.GroupBy(a => a.Alert.Account).ToDictionary(g => g.Key, g => g.First().AccountStatus);
        var analysts = await GetActiveAnalystsAsync();
        return new CaseDetailViewModel(row, alerts.Select(a => a.Alert).ToList(), statuses, analysts, actorUserId);
    }

    public Task<ProcResult> CreateCaseAsync(int actorUserId, string title, string priority, int alertId) =>
        db.ExecProcAsync("dbo.usp_CreateCase",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@Title", SqlDbType.NVarChar, title, 100),
            Param("@Priority", SqlDbType.VarChar, priority, 6),
            Param("@AlertIdsCsv", SqlDbType.VarChar, alertId.ToString(), 200),
            new SqlParameter("@CaseId", SqlDbType.Int) { Direction = ParameterDirection.Output },
            new SqlParameter("@CaseNumber", SqlDbType.VarChar, 15) { Direction = ParameterDirection.Output });

    public Task<ProcResult> AddNoteAsync(int actorUserId, int caseId, string noteText, string actionType = "Note") =>
        db.ExecProcAsync("dbo.usp_AddCaseNote",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@CaseId", SqlDbType.Int, caseId),
            Param("@ActionType", SqlDbType.VarChar, actionType, 14),
            Param("@NoteText", SqlDbType.NVarChar, noteText, 1000),
            new SqlParameter("@NoteId", SqlDbType.Int) { Direction = ParameterDirection.Output });

    public Task<ProcResult> ReassignCaseAsync(int actorUserId, int caseId, int assigneeUserId) =>
        db.ExecProcAsync("dbo.usp_UpdateCase",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@CaseId", SqlDbType.Int, caseId),
            Param("@Action", SqlDbType.VarChar, "Reassign", 15),
            Param("@NewStatus", SqlDbType.VarChar, null, 10),
            Param("@AssignedTo", SqlDbType.Int, assigneeUserId),
            Param("@Resolution", SqlDbType.NVarChar, null, 1000));

    public Task<ProcResult> ChangeCaseStatusAsync(int actorUserId, int caseId, string newStatus, string? resolution)
    {
        var action = newStatus is "Cleared" or "Closed" ? "Close" : "Status";
        return db.ExecProcAsync("dbo.usp_UpdateCase",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@CaseId", SqlDbType.Int, caseId),
            Param("@Action", SqlDbType.VarChar, action, 15),
            Param("@NewStatus", SqlDbType.VarChar, newStatus, 10),
            Param("@AssignedTo", SqlDbType.Int, null),
            Param("@Resolution", SqlDbType.NVarChar, resolution, 1000));
    }

    public async Task<int?> GetAccountIdByNumberAsync(string accountNumber)
    {
        var id = await db.ScalarAsync("EXEC dbo.usp_FindOversightAccount @Number = @Number;",
            Param("@Number", SqlDbType.Char, accountNumber, 12));
        return id is int i ? i : null;
    }

    public Task<ProcResult> FreezeCaseAccountAsync(int actorUserId, int caseId, int accountId, string reason) =>
        db.ExecProcAsync("dbo.usp_FreezeCaseAccount",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@CaseId", SqlDbType.Int, caseId),
            Param("@AccountId", SqlDbType.Int, accountId),
            Param("@Reason", SqlDbType.NVarChar, reason, 500));

    private static SqlParameter Param(string name, SqlDbType type, object? value, int size = 0)
    {
        var p = size > 0 ? new SqlParameter(name, type, size) : new SqlParameter(name, type);
        p.Value = value ?? DBNull.Value;
        return p;
    }
}
