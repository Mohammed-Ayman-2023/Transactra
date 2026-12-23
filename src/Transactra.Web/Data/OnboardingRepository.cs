using System.Data;
using System.Text.Json;
using MySqlConnector;
using Transactra.Web.Models.Onboarding;

namespace Transactra.Web.Data;

public sealed class OnboardingRepository(Db db)
{
    private static readonly JsonSerializerOptions JsonOptions = new(JsonSerializerDefaults.Web);
    private const string Read = "CALL usp_ReadOnboarding(@ActorUserId, @ApplicationId, @Part)";

    public async Task<ApplicationStatusViewModel?> GetAsync(int actor, int? id = null, bool screening = false)
    {
        var rows = await ReadAsync(actor, id, "Application", Application);
        var application = rows.SingleOrDefault()?.Application;
        if (application == null) return null;
        application.Form.Documents = await ReadAsync(actor, application.Id, "Documents", r => new DocumentInput
        {
            DocumentType = r.GetString(0), ReferenceNumber = r.GetString(1),
            IssueDate = DateOnly.FromDateTime(r.GetDateTime(2)), ExpiryDate = DateOnly.FromDateTime(r.GetDateTime(3))
        });
        var timeline = await ReadAsync(actor, application.Id, "Timeline", r => new TimelineStep(r.GetString(0) switch
        {
            "ApplicationSubmitted" => "Submitted",
            "ApplicationReviewStarted" => "Under review",
            "ApplicationResubmitted" => "Resubmitted",
            _ => String(r, 2) ?? "Decided"
        }, r.GetDateTime(1)));
        if (timeline.Count > 0) application.Timeline = timeline;
        if (screening)
            application.Screening = await ReadAsync(actor, application.Id, "Screening", r =>
                new ScreeningResultRow(r.GetInt16(1), r.GetString(2), String(r, 3), String(r, 4), String(r, 5))
                { ScreeningId = r.GetInt32(0), Disposition = String(r, 6), Reason = String(r, 7) });
        return application;
    }

    public Task<List<QueueRow>> QueueAsync(int actor) => ReadAsync(actor, null, "Queue", Application);

    public Task<ProcResult> SaveAsync(int actor, int? id, ApplicationForm form)
    {
        var application = Parameter("@ApplicationId", MySqlDbType.Int32, id);
        if (!id.HasValue) application.Direction = ParameterDirection.Output;
        return db.ExecProcAsync(id.HasValue ? "usp_ResubmitApplication" : "usp_SubmitApplication",
            Actor(actor), application, Parameter("@FullName", MySqlDbType.VarChar, form.FullName, 100),
            Parameter("@DateOfBirth", MySqlDbType.Date, form.DateOfBirth), Parameter("@Phone", MySqlDbType.VarChar, form.Phone, 11),
            Parameter("@City", MySqlDbType.VarChar, form.City, 50), Parameter("@IdentityRef", MySqlDbType.VarChar, form.IdentityRef, 14),
            Parameter("@DocumentsJson", MySqlDbType.VarChar, JsonSerializer.Serialize(form.Documents, JsonOptions), -1));
    }

    public Task<ProcResult> ReviewAsync(int actor, int id) => db.ExecProcAsync("usp_StartApplicationReview",
        Actor(actor), Parameter("@ApplicationId", MySqlDbType.Int32, id));
    public Task<ProcResult> ScreenAsync(int actor, int id) => db.ExecProcAsync("usp_RunScreening",
        Actor(actor), Parameter("@ApplicationId", MySqlDbType.Int32, id),
        new MySqlParameter("@Matches", MySqlDbType.Int32) { Direction = ParameterDirection.Output });
    public Task<ProcResult> DispositionAsync(int actor, DispositionForm form) => db.ExecProcAsync("usp_DispositionMatch",
        Actor(actor), Parameter("@ScreeningId", MySqlDbType.Int32, form.ScreeningId),
        Parameter("@Disposition", MySqlDbType.VarChar, form.Disposition, 13), Parameter("@Reason", MySqlDbType.VarChar, form.Reason, 500));
    public Task<ProcResult> DecideAsync(int actor, int id, DecisionForm form) => db.ExecProcAsync("usp_DecideApplication",
        Actor(actor), Parameter("@ApplicationId", MySqlDbType.Int32, id), Parameter("@Decision", MySqlDbType.VarChar, form.Decision, 10),
        Parameter("@RiskLevel", MySqlDbType.VarChar, form.RiskLevel, 6), Parameter("@TierId", MySqlDbType.Byte, form.TierId),
        Parameter("@Reason", MySqlDbType.VarChar, form.Reason, 500));

    private Task<List<T>> ReadAsync<T>(int actor, int? id, string part, Func<MySqlDataReader,T> map) =>
        db.QueryAsync(Read, map, Actor(actor), Parameter("@ApplicationId", MySqlDbType.Int32, id),
            Parameter("@Part", MySqlDbType.VarChar, part, 12));

    private static QueueRow Application(MySqlDataReader r)
    {
        var application = new ApplicationStatusViewModel
        {
            Id = r.GetInt32(0), UserId = r.GetInt32(1), Status = r.GetString(2), Revision = r.GetInt16(3),
            Submitted = r.GetDateTime(4), Reviewer = r.IsDBNull(5) ? null : r.GetInt32(5), Reason = String(r, 6),
            RiskLevel = String(r, 7), TierId = r.IsDBNull(8) ? null : r.GetByte(8),
            Form = new ApplicationForm
            {
                FullName = r.GetString(9), DateOfBirth = DateOnly.FromDateTime(r.GetDateTime(10)), Phone = r.GetString(11),
                City = r.GetString(12), IdentityRef = r.GetString(13)
            }
        };
        application.Timeline.Add(new("Submitted", application.Submitted));
        if (!r.IsDBNull(14)) application.Timeline.Add(new(application.Status, r.GetDateTime(14)));
        return new(application, r.GetString(15));
    }

    internal static MySqlParameter Actor(int id) => Parameter("@ActorUserId", MySqlDbType.Int32, id);
    internal static MySqlParameter Parameter(string name, MySqlDbType type, object? value, int size = 0) =>
        new(name, type, size) { Value = value ?? DBNull.Value };
    internal static string? String(MySqlDataReader reader, int index) => reader.IsDBNull(index) ? null : reader.GetString(index);
}
