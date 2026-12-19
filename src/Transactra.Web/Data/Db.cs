using System.Data;
using Microsoft.Data.SqlClient;

namespace Transactra.Web.Data;

public sealed class Db(IConfiguration configuration)
{
    public async Task<SqlConnection> OpenAsync()
    {
        var connection = new SqlConnection(configuration.GetConnectionString("Transactra")
            ?? throw new InvalidOperationException("ConnectionStrings:Transactra is required."));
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

    public async Task<List<T>> QueryAsync<T>(string sql, Func<SqlDataReader, T> map, params SqlParameter[] parameters)
    {
        await using var connection = await OpenAsync();
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.AddRange(parameters);
        await using var reader = await command.ExecuteReaderAsync();
        var rows = new List<T>();
        while (await reader.ReadAsync()) rows.Add(map(reader));
        return rows;
    }

    public async Task<object?> ScalarAsync(string sql, params SqlParameter[] parameters)
    {
        await using var connection = await OpenAsync();
        await using var command = new SqlCommand(sql, connection);
        command.Parameters.AddRange(parameters);
        var result = await command.ExecuteScalarAsync();
        return result is DBNull ? null : result;
    }

    public async Task<ProcResult> ExecProcAsync(string procedure, params SqlParameter[] parameters)
    {
        await using var connection = await OpenAsync();
        await using var command = new SqlCommand(procedure, connection) { CommandType = CommandType.StoredProcedure };
        command.Parameters.AddRange(parameters);
        var code = command.Parameters.Add("@ResultCode", SqlDbType.VarChar, 30);
        code.Direction = ParameterDirection.Output;
        await command.ExecuteNonQueryAsync();
        return new(code.Value as string ?? "UNEXPECTED_ERROR", parameters
            .Where(p => p.Direction is ParameterDirection.Output or ParameterDirection.InputOutput)
            .ToDictionary(p => p.ParameterName, p => p.Value is DBNull ? null : p.Value));
    }
}

public sealed record ProcResult(string Code, IReadOnlyDictionary<string, object?> Outputs)
{
    public bool Ok => Code == "OK";
}
