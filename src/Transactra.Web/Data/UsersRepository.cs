using System.Data;
using MySqlConnector;
using Transactra.Web.Models.Users;

namespace Transactra.Web.Data;

public sealed class UsersRepository(Db db)
{
    public Task<List<UserRow>> ListAsync(UserFilter filter)
    {
        var query = string.IsNullOrWhiteSpace(filter.Query) ? null : filter.Query.Trim();
        var role = string.IsNullOrWhiteSpace(filter.Role) ? null : filter.Role.Trim();
        var status = string.IsNullOrWhiteSpace(filter.Status) ? null : filter.Status.Trim();

        return db.QueryAsync("CALL usp_ListManagedUsers(@Query, @Status, @Role)", MapUser,
            Param("@Query", MySqlDbType.VarChar, query, 100),
            Param("@Status", MySqlDbType.VarChar, status, 8),
            Param("@Role", MySqlDbType.VarChar, role, 20));
    }

    public async Task<UserRow?> GetByIdAsync(int userId)
    {
        var rows = await db.QueryAsync("CALL usp_GetManagedUser(@UserId)", MapUser, Param("@UserId", MySqlDbType.Int32, userId));
        return rows.SingleOrDefault();
    }

    public Task<ProcResult> CreateStaffAsync(int actorUserId, string email, string displayName, string[] roles, string passwordHash) =>
        db.ExecProcAsync("usp_ManageUser",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@Action", MySqlDbType.VarChar, "Create", 20),
            Param("@UserId", MySqlDbType.Int32, null),
            Param("@Email", MySqlDbType.VarChar, email, 256),
            Param("@DisplayName", MySqlDbType.VarChar, displayName, 100),
            Param("@RolesCsv", MySqlDbType.VarChar, string.Join(",", roles.Distinct()), 100),
            Param("@PasswordHash", MySqlDbType.VarChar, passwordHash, 512),
            new MySqlParameter("@NewUserId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public Task<ProcResult> SetRolesAsync(int actorUserId, int targetUserId, string[] roles) =>
        db.ExecProcAsync("usp_ManageUser",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@Action", MySqlDbType.VarChar, "SetRoles", 20),
            Param("@UserId", MySqlDbType.Int32, targetUserId),
            Param("@Email", MySqlDbType.VarChar, null, 256),
            Param("@DisplayName", MySqlDbType.VarChar, null, 100),
            Param("@RolesCsv", MySqlDbType.VarChar, string.Join(",", roles.Distinct()), 100),
            Param("@PasswordHash", MySqlDbType.VarChar, null, 512),
            new MySqlParameter("@NewUserId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public Task<ProcResult> SetStatusAsync(int actorUserId, int targetUserId, bool activate) =>
        db.ExecProcAsync("usp_ManageUser",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@Action", MySqlDbType.VarChar, activate ? "Activate" : "Deactivate", 20),
            Param("@UserId", MySqlDbType.Int32, targetUserId),
            Param("@Email", MySqlDbType.VarChar, null, 256),
            Param("@DisplayName", MySqlDbType.VarChar, null, 100),
            Param("@RolesCsv", MySqlDbType.VarChar, null, 100),
            Param("@PasswordHash", MySqlDbType.VarChar, null, 512),
            new MySqlParameter("@NewUserId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public Task<ProcResult> UnlockAsync(int actorUserId, int targetUserId) =>
        db.ExecProcAsync("usp_ManageUser",
            Param("@ActorUserId", MySqlDbType.Int32, actorUserId),
            Param("@Action", MySqlDbType.VarChar, "Unlock", 20),
            Param("@UserId", MySqlDbType.Int32, targetUserId),
            Param("@Email", MySqlDbType.VarChar, null, 256),
            Param("@DisplayName", MySqlDbType.VarChar, null, 100),
            Param("@RolesCsv", MySqlDbType.VarChar, null, 100),
            Param("@PasswordHash", MySqlDbType.VarChar, null, 512),
            new MySqlParameter("@NewUserId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    private static UserRow MapUser(MySqlDataReader r) => new()
    {
        Id = r.GetInt32(0),
        Name = r.GetString(1),
        Email = r.GetString(2),
        Active = r.GetString(3) == "Active",
        LockoutEnd = r.IsDBNull(4) ? null : r.GetDateTime(4),
        MustChangePassword = r.GetBoolean(5),
        Roles = r.IsDBNull(6) ? [] : r.GetString(6).Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
    };

    private static MySqlParameter Param(string name, MySqlDbType type, object? value, int size = 0)
    {
        var p = size > 0 ? new MySqlParameter(name, type, size) : new MySqlParameter(name, type);
        p.Value = value ?? DBNull.Value;
        return p;
    }
}
