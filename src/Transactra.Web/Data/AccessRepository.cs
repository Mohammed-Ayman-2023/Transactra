using System.Data;
using System.Security.Cryptography;
using System.Text;
using MySqlConnector;

namespace Transactra.Web.Data;

public sealed record PersonaRow(int UserId, string Label, string DisplayName, string Email, string Roles);

/// <summary>Invitations, password resets and training personas for the current organization (procedures in R__60_access_tokens.sql).</summary>
public sealed class AccessRepository(Db db)
{
    /// <summary>Creates a random single-use token and returns it; only its SHA-256 hash is stored.</summary>
    public async Task<(ProcResult Result, string Token)> CreateTokenAsync(int? actorUserId, int userId, string purpose, int lifetimeMinutes)
    {
        var token = Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)).TrimEnd('=').Replace('+', '-').Replace('/', '_');
        var result = await db.ExecProcAsync("usp_CreateAuthToken",
            new MySqlParameter("@ActorUserId", (object?)actorUserId ?? DBNull.Value),
            new MySqlParameter("@UserId", userId),
            new MySqlParameter("@Purpose", purpose),
            new MySqlParameter("@TokenHash", Hash(token)) { MySqlDbType = MySqlDbType.Binary, Size = 32 },
            new MySqlParameter("@LifetimeMinutes", lifetimeMinutes));
        return (result, token);
    }

    public Task<ProcResult> ConsumeTokenAsync(string token, string purpose, string newPasswordHash) =>
        db.ExecProcAsync("usp_ConsumeAuthToken",
            new MySqlParameter("@TokenHash", Hash(token)) { MySqlDbType = MySqlDbType.Binary, Size = 32 },
            new MySqlParameter("@Purpose", purpose),
            new MySqlParameter("@NewPasswordHash", newPasswordHash),
            new MySqlParameter("@UserId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public async Task<bool> TokenUsableAsync(string token, string purpose) =>
        Convert.ToInt32(await db.ScalarAsync(
            "SELECT COUNT(*) FROM auth_tokens WHERE tokenHash = @h AND purpose = @p AND usedAt IS NULL AND expiresAt > NOW()",
            new MySqlParameter("@h", Hash(token)) { MySqlDbType = MySqlDbType.Binary, Size = 32 }, new MySqlParameter("@p", purpose))) > 0;

    private static byte[] Hash(string token) => SHA256.HashData(Encoding.UTF8.GetBytes(token));

    public Task<List<PersonaRow>> PersonasAsync() => db.QueryAsync(
        """
        SELECT p.userId, p.label, u.displayName, u.email, COALESCE(GROUP_CONCAT(r.name ORDER BY r.roleId SEPARATOR ','), '')
        FROM training_personas p JOIN users u ON u.userId = p.userId
        LEFT JOIN user_roles ur ON ur.userId = u.userId LEFT JOIN roles r ON r.roleId = ur.roleId
        WHERE u.status = 'Active'
        GROUP BY p.userId, p.label, u.displayName, u.email ORDER BY p.userId
        """, r => new PersonaRow(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4)));

    public Task<ProcResult> StartPracticeAsync(int actorUserId, int personaUserId) =>
        db.ExecProcAsync("usp_StartPracticeSession", new MySqlParameter("@ActorUserId", actorUserId), new MySqlParameter("@PersonaUserId", personaUserId));

    /// <summary>Public demo organization: anyone may practise; the switch is still audited (actor unknown).</summary>
    public Task<ProcResult> AuditPublicPracticeAsync(int personaUserId) =>
        db.ExecProcAsync("usp_WriteAudit", new MySqlParameter("@ActorUserId", DBNull.Value), new MySqlParameter("@ActionType", "PracticeAs"),
            new MySqlParameter("@EntityType", "User"), new MySqlParameter("@EntityId", personaUserId.ToString()),
            new MySqlParameter("@Outcome", "Success"), new MySqlParameter("@Details", "{\"publicDemo\":true}"));

    public async Task<(string Name, string Email, string Roles)?> UserForSignInAsync(int userId) => (await db.QueryAsync(
        """
        SELECT u.displayName, u.email, COALESCE(GROUP_CONCAT(r.name ORDER BY r.roleId SEPARATOR ','), '')
        FROM users u LEFT JOIN user_roles ur ON ur.userId = u.userId LEFT JOIN roles r ON r.roleId = ur.roleId
        WHERE u.userId = @u AND u.status = 'Active' GROUP BY u.userId, u.displayName, u.email
        """, r => (r.GetString(0), r.GetString(1), r.GetString(2)), new MySqlParameter("@u", userId))).Cast<(string, string, string)?>().FirstOrDefault();
}
