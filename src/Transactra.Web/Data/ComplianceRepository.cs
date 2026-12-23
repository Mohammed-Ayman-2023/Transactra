using System.Data;
using MySqlConnector;
using Transactra.Web.Models.Compliance;

namespace Transactra.Web.Data;

public sealed class ComplianceRepository(Db db)
{
    public Task<List<FraudRuleRow>> GetRulesAsync() => db.QueryAsync("CALL usp_ListFraudRules()", r => new FraudRuleRow(
        r.GetByte(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4),
        r.GetInt32(5), r.IsDBNull(6) ? null : r.GetInt32(6), r.IsDBNull(7) ? null : r.GetDecimal(7), r.GetBoolean(8)));

    public async Task<Dictionary<int, int>> GetAlertCountsLast30DaysAsync()
    {
        var rows = await db.QueryAsync("CALL usp_CountRecentAlertsByRule()", r => (RuleId: (int)r.GetByte(0), Count: r.GetInt32(1)));
        return rows.ToDictionary(x => x.RuleId, x => x.Count);
    }

    public Task<ProcResult> UpdateRuleAsync(int actorUserId, FraudRuleEditForm form)
    {
        var amt = new MySqlParameter("@ThresholdAmount", MySqlDbType.Decimal) { Precision = 18, Scale = 2, Value = (object?)form.ThresholdAmount ?? DBNull.Value };
        return db.ExecProcAsync("usp_UpdateFraudRule",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@RuleId", MySqlDbType.Byte, (byte)form.Id),
            Param("@Severity", MySqlDbType.VarChar, form.Severity, 6),
            Param("@WindowMinutes", MySqlDbType.Int32, form.WindowMinutes),
            Param("@ThresholdCount", MySqlDbType.Int32, form.ThresholdCount),
            amt,
            Param("@IsActive", MySqlDbType.Bool, form.Active));
    }

    public Task<List<AlertRow>> GetAlertsAsync(AlertFilter filter)
    {
        var severity = string.IsNullOrWhiteSpace(filter.Severity) ? null : filter.Severity;
        var status = string.IsNullOrWhiteSpace(filter.Status) ? null : filter.Status;
        return db.QueryAsync("CALL usp_ListComplianceAlerts(@Severity, @RuleId, @Status)", r => new AlertRow
            {
                Id = r.GetInt32(0), RuleId = r.GetByte(1), Severity = r.GetString(2), Status = r.GetString(3),
                Summary = r.GetString(4), Account = r.GetString(5), Customer = r.GetString(6),
                Created = r.GetDateTime(7), CaseId = r.IsDBNull(8) ? null : r.GetInt32(8),
                Disposition = r.IsDBNull(9) ? null : r.GetString(9)
            },
            Param("@Severity", MySqlDbType.VarChar, severity, 6),
            Param("@RuleId", MySqlDbType.Byte, filter.Rule.HasValue ? (byte)filter.Rule.Value : null),
            Param("@Status", MySqlDbType.VarChar, status, 11));
    }

    public async Task<(AlertRow Alert, FraudRuleRow Rule, string? CaseNumber)?> GetAlertDetailAsync(int alertId)
    {
        var alertRows = await db.QueryAsync("CALL usp_GetComplianceAlert(@AlertId)", r => (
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
            ), Param("@AlertId", MySqlDbType.Int32, alertId));

        if (alertRows.Count == 0) return null;
        var item = alertRows[0];

        var transfers = await db.QueryAsync("CALL usp_ListAlertTransfers(@AlertId)", r => new LinkedTransfer(r.GetString(0), r.GetDateTime(1), r.GetString(2), r.GetString(3), r.GetDecimal(4)),
            Param("@AlertId", MySqlDbType.Int32, alertId));
        item.Alert.Transfers.AddRange(transfers);
        return (item.Alert, item.Rule, item.CaseNumber);
    }

    public Task<ProcResult> DismissAlertAsync(int actorUserId, int alertId, string reason, string disposition = "FalsePositive") =>
        db.ExecProcAsync("usp_DismissAlert",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@AlertId", MySqlDbType.Int32, alertId),
            Param("@Disposition", MySqlDbType.VarChar, disposition, 13),
            Param("@Reason", MySqlDbType.VarChar, reason, 500));

    public async Task<Dictionary<int, string>> GetActiveAnalystsAsync()
    {
        var rows = await db.QueryAsync("CALL usp_ListCaseAnalysts()", r => (Id: r.GetInt32(0), Name: r.GetString(1)));
        return rows.ToDictionary(x => x.Id, x => x.Name);
    }

    public async Task<(List<CaseRow> Cases, Dictionary<int, int> AlertCounts)> GetCasesAsync()
    {
        var rows = await db.QueryAsync("CALL usp_ListComplianceCases()", r => (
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
        var caseRows = await db.QueryAsync("CALL usp_GetComplianceCase(@CaseId)", r => new CaseRow
            {
                Id = r.GetInt32(0), Number = r.GetString(1), Title = r.GetString(2), Status = r.GetString(3),
                Priority = r.GetString(4), Assignee = r.GetInt32(5), Opened = r.GetDateTime(6),
                Resolution = r.IsDBNull(7) ? null : r.GetString(7)
            }, Param("@CaseId", MySqlDbType.Int32, caseId));

        if (caseRows.Count == 0) return null;
        var row = caseRows[0];

        var notes = await db.QueryAsync("CALL usp_ListCaseNotes(@CaseId)", r => new CaseNoteRow(r.GetDateTime(0), r.GetString(1), r.GetString(2), r.GetString(3)),
            Param("@CaseId", MySqlDbType.Int32, caseId));
        row.Notes.AddRange(notes);

        var alerts = await db.QueryAsync("CALL usp_ListCaseAlerts(@CaseId)", r => (
                Alert: new AlertRow
                {
                    Id = r.GetInt32(0), RuleId = r.GetByte(1), Severity = r.GetString(2), Status = r.GetString(3),
                    Summary = r.GetString(4), Account = r.GetString(5), Customer = r.GetString(6),
                    Created = r.GetDateTime(7), CaseId = r.IsDBNull(8) ? null : r.GetInt32(8),
                    Disposition = r.IsDBNull(9) ? null : r.GetString(9)
                },
                AccountStatus: r.GetString(10)),
            Param("@CaseId", MySqlDbType.Int32, caseId));

        var statuses = alerts.GroupBy(a => a.Alert.Account).ToDictionary(g => g.Key, g => g.First().AccountStatus);
        var analysts = await GetActiveAnalystsAsync();
        return new CaseDetailViewModel(row, alerts.Select(a => a.Alert).ToList(), statuses, analysts, actorUserId);
    }

    public Task<ProcResult> CreateCaseAsync(int actorUserId, string title, string priority, int alertId) =>
        db.ExecProcAsync("usp_CreateCase",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@Title", MySqlDbType.VarChar, title, 100),
            Param("@Priority", MySqlDbType.VarChar, priority, 6),
            Param("@AlertIdsCsv", MySqlDbType.VarChar, alertId.ToString(), 200),
            new MySqlParameter("@CaseId", MySqlDbType.Int32) { Direction = ParameterDirection.Output },
            new MySqlParameter("@CaseNumber", MySqlDbType.VarChar, 15) { Direction = ParameterDirection.Output });

    public Task<ProcResult> AddNoteAsync(int actorUserId, int caseId, string noteText, string actionType = "Note") =>
        db.ExecProcAsync("usp_AddCaseNote",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@CaseId", MySqlDbType.Int32, caseId),
            Param("@ActionType", MySqlDbType.VarChar, actionType, 14),
            Param("@NoteText", MySqlDbType.VarChar, noteText, 1000),
            new MySqlParameter("@NoteId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public Task<ProcResult> ReassignCaseAsync(int actorUserId, int caseId, int assigneeUserId) =>
        db.ExecProcAsync("usp_UpdateCase",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@CaseId", MySqlDbType.Int32, caseId),
            Param("@Action", MySqlDbType.VarChar, "Reassign", 15),
            Param("@NewStatus", MySqlDbType.VarChar, null, 10),
            Param("@AssignedTo", MySqlDbType.Int32, assigneeUserId),
            Param("@Resolution", MySqlDbType.VarChar, null, 1000));

    public Task<ProcResult> ChangeCaseStatusAsync(int actorUserId, int caseId, string newStatus, string? resolution)
    {
        var action = newStatus is "Cleared" or "Closed" ? "Close" : "Status";
        return db.ExecProcAsync("usp_UpdateCase",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@CaseId", MySqlDbType.Int32, caseId),
            Param("@Action", MySqlDbType.VarChar, action, 15),
            Param("@NewStatus", MySqlDbType.VarChar, newStatus, 10),
            Param("@AssignedTo", MySqlDbType.Int32, null),
            Param("@Resolution", MySqlDbType.VarChar, resolution, 1000));
    }

    public async Task<int?> GetAccountIdByNumberAsync(string accountNumber)
    {
        var id = await db.ScalarAsync("CALL usp_FindOversightAccount(@Number)",
            Param("@Number", MySqlDbType.VarChar, accountNumber, 12));
        return id is null ? null : Convert.ToInt32(id);
    }

    public Task<ProcResult> FreezeCaseAccountAsync(int actorUserId, int caseId, int accountId, string reason) =>
        db.ExecProcAsync("usp_FreezeCaseAccount",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@CaseId", MySqlDbType.Int32, caseId),
            Param("@AccountId", MySqlDbType.Int32, accountId),
            Param("@Reason", MySqlDbType.VarChar, reason, 500));

    private static MySqlParameter Param(string name, MySqlDbType type, object? value, int size = 0)
    {
        var p = size > 0 ? new MySqlParameter(name, type, size) : new MySqlParameter(name, type);
        p.Value = value ?? DBNull.Value;
        return p;
    }
}
