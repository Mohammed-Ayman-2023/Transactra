using System.Data;
using Microsoft.Data.SqlClient;
using Transactra.Web.Models.Users;

namespace Transactra.Web.Data;

public sealed class UsersRepository(Db db)
{
    public Task<List<UserRow>> ListAsync(UserFilter filter)
    {
        var query = string.IsNullOrWhiteSpace(filter.Query) ? null : filter.Query.Trim();
        var role = string.IsNullOrWhiteSpace(filter.Role) ? null : filter.Role.Trim();
        var status = string.IsNullOrWhiteSpace(filter.Status) ? null : filter.Status.Trim();

        const string sql = """
            SELECT u.userId,
                   u.displayName,
                   u.email,
                   u.status,
                   u.lockoutEndAt,
                   u.mustChangePassword,
                   STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name) AS roles
            FROM dbo.users u
            LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
            LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
            WHERE (@Query IS NULL OR u.displayName LIKE N'%' + @Query + N'%' OR u.email LIKE N'%' + @Query + N'%')
              AND (@Status IS NULL OR u.status = @Status)
              AND (@Role IS NULL OR EXISTS (
                    SELECT 1 FROM dbo.user_roles x
                    JOIN dbo.roles xr ON xr.roleId = x.roleId
                    WHERE x.userId = u.userId AND xr.name = @Role))
            GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword
            ORDER BY u.displayName, u.userId;
            """;

        return db.QueryAsync(sql, MapUser,
            Param("@Query", SqlDbType.NVarChar, query, 100),
            Param("@Status", SqlDbType.VarChar, status, 8),
            Param("@Role", SqlDbType.VarChar, role, 20));
    }

    public async Task<UserRow?> GetByIdAsync(int userId)
    {
        const string sql = """
            SELECT u.userId,
                   u.displayName,
                   u.email,
                   u.status,
                   u.lockoutEndAt,
                   u.mustChangePassword,
                   STRING_AGG(r.name, ',') WITHIN GROUP (ORDER BY r.name) AS roles
            FROM dbo.users u
            LEFT JOIN dbo.user_roles ur ON ur.userId = u.userId
            LEFT JOIN dbo.roles r ON r.roleId = ur.roleId
            WHERE u.userId = @UserId
            GROUP BY u.userId, u.displayName, u.email, u.status, u.lockoutEndAt, u.mustChangePassword;
            """;
        var rows = await db.QueryAsync(sql, MapUser, Param("@UserId", SqlDbType.Int, userId));
        return rows.SingleOrDefault();
    }

    public Task<ProcResult> CreateStaffAsync(int actorUserId, string email, string displayName, string[] roles, string passwordHash) =>
        db.ExecProcAsync("dbo.usp_ManageUser",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@Action", SqlDbType.VarChar, "Create", 20),
            Param("@UserId", SqlDbType.Int, null),
            Param("@Email", SqlDbType.NVarChar, email, 256),
            Param("@DisplayName", SqlDbType.NVarChar, displayName, 100),
            Param("@RolesCsv", SqlDbType.VarChar, string.Join(",", roles.Distinct()), 100),
            Param("@PasswordHash", SqlDbType.NVarChar, passwordHash, 512),
            new SqlParameter("@NewUserId", SqlDbType.Int) { Direction = ParameterDirection.Output });

    public Task<ProcResult> SetRolesAsync(int actorUserId, int targetUserId, string[] roles) =>
        db.ExecProcAsync("dbo.usp_ManageUser",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@Action", SqlDbType.VarChar, "SetRoles", 20),
            Param("@UserId", SqlDbType.Int, targetUserId),
            Param("@Email", SqlDbType.NVarChar, null, 256),
            Param("@DisplayName", SqlDbType.NVarChar, null, 100),
            Param("@RolesCsv", SqlDbType.VarChar, string.Join(",", roles.Distinct()), 100),
            Param("@PasswordHash", SqlDbType.NVarChar, null, 512),
            new SqlParameter("@NewUserId", SqlDbType.Int) { Direction = ParameterDirection.Output });

    public Task<ProcResult> SetStatusAsync(int actorUserId, int targetUserId, bool activate) =>
        db.ExecProcAsync("dbo.usp_ManageUser",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@Action", SqlDbType.VarChar, activate ? "Activate" : "Deactivate", 20),
            Param("@UserId", SqlDbType.Int, targetUserId),
            Param("@Email", SqlDbType.NVarChar, null, 256),
            Param("@DisplayName", SqlDbType.NVarChar, null, 100),
            Param("@RolesCsv", SqlDbType.VarChar, null, 100),
            Param("@PasswordHash", SqlDbType.NVarChar, null, 512),
            new SqlParameter("@NewUserId", SqlDbType.Int) { Direction = ParameterDirection.Output });

    public Task<ProcResult> UnlockAsync(int actorUserId, int targetUserId) =>
        db.ExecProcAsync("dbo.usp_ManageUser",
            Param("@ActorUserId", SqlDbType.Int, actorUserId),
            Param("@Action", SqlDbType.VarChar, "Unlock", 20),
            Param("@UserId", SqlDbType.Int, targetUserId),
            Param("@Email", SqlDbType.NVarChar, null, 256),
            Param("@DisplayName", SqlDbType.NVarChar, null, 100),
            Param("@RolesCsv", SqlDbType.VarChar, null, 100),
            Param("@PasswordHash", SqlDbType.NVarChar, null, 512),
            new SqlParameter("@NewUserId", SqlDbType.Int) { Direction = ParameterDirection.Output });

    private static UserRow MapUser(SqlDataReader r) => new()
    {
        Id = r.GetInt32(0),
        Name = r.GetString(1),
        Email = r.GetString(2),
        Active = r.GetString(3) == "Active",
        LockoutEnd = r.IsDBNull(4) ? null : r.GetDateTime(4),
        MustChangePassword = r.GetBoolean(5),
        Roles = r.IsDBNull(6) ? [] : r.GetString(6).Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
    };

    private static SqlParameter Param(string name, SqlDbType type, object? value, int size = 0)
    {
        var p = size > 0 ? new SqlParameter(name, type, size) : new SqlParameter(name, type);
        p.Value = value ?? DBNull.Value;
        return p;
    }
}
