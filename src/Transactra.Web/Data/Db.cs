using System.Collections.Concurrent;
using System.Data;
using System.Text;
using MySqlConnector;

namespace Transactra.Web.Data;

public sealed class Db(Transactra.Web.Platform.PlatformDb platform)
{
    // Stored-procedure parameter lists, read once per procedure from information_schema.
    private static readonly ConcurrentDictionary<string, IReadOnlyList<(string Name, string Mode)>> ProcParameters =
        new(StringComparer.OrdinalIgnoreCase);

    public async Task<MySqlConnection> OpenAsync()
    {
        // Every banking query runs as the current organization's own MySQL login, inside its own database.
        var organization = Transactra.Web.Platform.TenantContext.Current
            ?? throw new InvalidOperationException("No organization is selected for this request.");
        var connection = new MySqlConnection(platform.TenantConnectionString(organization));
        try
        {
            await connection.OpenAsync();
            return connection;
        }
        catch
        {
            await connection.DisposeAsync();
            throw;
        }
    }

    public async Task<List<T>> QueryAsync<T>(string sql, Func<MySqlDataReader, T> map, params MySqlParameter[] parameters)
    {
        await using var connection = await OpenAsync();
        await using var command = new MySqlCommand(sql, connection);
        command.Parameters.AddRange(parameters);
        await using var reader = await command.ExecuteReaderAsync();
        var rows = new List<T>();
        while (await reader.ReadAsync()) rows.Add(map(reader));
        return rows;
    }

    public async Task<object?> ScalarAsync(string sql, params MySqlParameter[] parameters)
    {
        await using var connection = await OpenAsync();
        await using var command = new MySqlCommand(sql, connection);
        command.Parameters.AddRange(parameters);
        var result = await command.ExecuteScalarAsync();
        return result is DBNull ? null : result;
    }

    /// <summary>
    /// Calls a write procedure. The C# side names parameters as in the T-SQL original (@ActorUserId, @ResultCode);
    /// the MySQL procedures name them pActorUserId, pResultCode. Each procedure parameter is bound to the caller's
    /// parameter of the same name; an input the caller omits is passed as NULL (the T-SQL procedures had defaults there,
    /// the MySQL ones treat NULL as that default). Outputs come back keyed by the caller's names, with the CLR type the
    /// caller declared (int, decimal, string).
    /// </summary>
    public async Task<ProcResult> ExecProcAsync(string procedure, params MySqlParameter[] parameters)
    {
        await using var connection = await OpenAsync();
        var procParameters = await GetProcParametersAsync(connection, procedure);
        var callerByName = parameters.ToDictionary(p => Bare(p.ParameterName), StringComparer.OrdinalIgnoreCase);
        var unknown = callerByName.Keys.Where(k => !procParameters.Any(pp => string.Equals(pp.Name, "p" + k, StringComparison.OrdinalIgnoreCase))).ToList();
        if (unknown.Count > 0)
            throw new InvalidOperationException($"{procedure} has no parameter(s) {string.Join(", ", unknown)}.");

        await using var command = new MySqlCommand(procedure, connection) { CommandType = CommandType.StoredProcedure };
        var outputs = new List<(string CallerName, MySqlParameter Parameter, MySqlDbType Type)>();
        MySqlParameter? code = null;
        foreach (var (name, mode) in procParameters)
        {
            var bare = name.StartsWith('p') ? name[1..] : name;
            callerByName.TryGetValue(bare, out var caller);
            var parameter = new MySqlParameter("@" + name, caller?.Value ?? DBNull.Value)
            {
                Direction = mode switch { "OUT" => ParameterDirection.Output, "INOUT" => ParameterDirection.InputOutput, _ => ParameterDirection.Input },
            };
            if (caller is not null)
            {
                parameter.MySqlDbType = caller.MySqlDbType;
                if (caller.Size > 0) parameter.Size = caller.Size;
                if (caller.Precision > 0) parameter.Precision = caller.Precision;
                if (caller.Scale > 0) parameter.Scale = caller.Scale;
            }
            command.Parameters.Add(parameter);
            if (string.Equals(bare, "ResultCode", StringComparison.OrdinalIgnoreCase)) code = parameter;
            else if (mode != "IN" && caller is not null) outputs.Add((caller.ParameterName, parameter, caller.MySqlDbType));
        }
        await command.ExecuteNonQueryAsync();

        var values = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
        foreach (var (callerName, parameter, type) in outputs)
        {
            var value = Normalize(parameter.Value, type);
            values[callerName] = value;
            var caller = callerByName[Bare(callerName)];
            caller.Value = value ?? DBNull.Value;
        }
        var resultCode = Normalize(code?.Value, MySqlDbType.VarChar) as string;
        // Procedures without a result code (read procedures called through here) succeed unless they throw.
        return new(code is null ? "OK" : resultCode ?? "UNEXPECTED_ERROR", values);
    }

    private static string Bare(string name) => name.TrimStart('@', '?');

    private static object? Normalize(object? value, MySqlDbType type)
    {
        if (value is null or DBNull) return null;
        if (value is byte[] bytes && type is not (MySqlDbType.Binary or MySqlDbType.VarBinary or MySqlDbType.Blob))
            value = Encoding.UTF8.GetString(bytes);
        return type switch
        {
            MySqlDbType.Int32 or MySqlDbType.Int24 or MySqlDbType.Int16 or MySqlDbType.Byte or MySqlDbType.UByte => Convert.ToInt32(value),
            MySqlDbType.Int64 => Convert.ToInt64(value),
            MySqlDbType.Decimal or MySqlDbType.NewDecimal => Convert.ToDecimal(value),
            MySqlDbType.VarChar or MySqlDbType.VarString or MySqlDbType.String or MySqlDbType.Text => Convert.ToString(value),
            MySqlDbType.Bool => Convert.ToBoolean(value),
            _ => value,
        };
    }

    private static async Task<IReadOnlyList<(string Name, string Mode)>> GetProcParametersAsync(MySqlConnection connection, string procedure)
    {
        // Every organization database has the same routines, so parameter lists are shared across organizations.
        if (ProcParameters.TryGetValue(procedure, out var cached)) return cached;
        await using var command = new MySqlCommand(
            """
            SELECT PARAMETER_NAME, PARAMETER_MODE FROM information_schema.parameters
            WHERE SPECIFIC_SCHEMA = DATABASE() AND SPECIFIC_NAME = @Name AND ROUTINE_TYPE = 'PROCEDURE' AND ORDINAL_POSITION > 0
            ORDER BY ORDINAL_POSITION
            """, connection);
        command.Parameters.AddWithValue("@Name", procedure);
        var list = new List<(string, string)>();
        await using (var reader = await command.ExecuteReaderAsync())
            while (await reader.ReadAsync()) list.Add((reader.GetString(0), reader.GetString(1)));
        if (list.Count == 0)
        {
            await using var exists = new MySqlCommand(
                "SELECT COUNT(*) FROM information_schema.routines WHERE ROUTINE_SCHEMA = DATABASE() AND ROUTINE_NAME = @Name AND ROUTINE_TYPE = 'PROCEDURE'",
                connection);
            exists.Parameters.AddWithValue("@Name", procedure);
            if (Convert.ToInt32(await exists.ExecuteScalarAsync()) == 0)
                throw new InvalidOperationException($"Stored procedure {procedure} is not installed. Run build_database_mysql.sql.");
        }
        ProcParameters[procedure] = list;
        return list;
    }
}

public sealed record ProcResult(string Code, IReadOnlyDictionary<string, object?> Outputs)
{
    public bool Ok => Code == "OK";
}
