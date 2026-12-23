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

        return db.QueryAsync("EXEC dbo.usp_ListManagedUsers @Query = @Query, @Status = @Status, @Role = @Role;", MapUser,
            Param("@Query", SqlDbType.NVarChar, query, 100),
            Param("@Status", SqlDbType.VarChar, status, 8),
            Param("@Role", SqlDbType.VarChar, role, 20));
    }

    public async Task<UserRow?> GetByIdAsync(int userId)
    {
        var rows = await db.QueryAsync("EXEC dbo.usp_GetManagedUser @UserId = @UserId;", MapUser, Param("@UserId", SqlDbType.Int, userId));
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
