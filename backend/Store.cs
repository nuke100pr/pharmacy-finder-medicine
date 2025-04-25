using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;
using Microsoft.Data.SqlClient;
using System.Data;
using System.Globalization;
using System.Text.Json;

public sealed class Problem(int status, string message) : Exception(message)
{
    public int Status => status;
    public static void Require(bool condition, string message = "Invalid input", int code = 422)
    {
        if (!condition) throw new Problem(code, message);
    }
}
public sealed class Store(DbContextOptions<Store> options) : DbContext(options)
{
    public DbSet<Principal> Users => Set<Principal>();
    public int Write(FormattableString sql) => Database.ExecuteSqlInterpolated(sql);
    public void Change(FormattableString sql)
    {
        Problem.Require(Write(sql) > 0, "Record unavailable or state changed", 409);
    }
    public T Atomic<T>(Func<T> action)
    {
        using var tx = Database.BeginTransaction(IsolationLevel.Serializable);
        var response = action(); tx.Commit(); return response;
    }
    // All interpolation arguments become bound values. Column names come from static projections.
    public List<Dictionary<string, object?>> Rows(FormattableString sql)
    {
        var connection = Database.GetDbConnection();
        if (connection.State != ConnectionState.Open) Database.OpenConnection();
        using var cmd = connection.CreateCommand();
        cmd.Transaction = Database.CurrentTransaction?.GetDbTransaction();
        var names = sql.GetArguments().Select((v, i) =>
        {
            var name = "@v" + i;
            cmd.Parameters.Add(new SqlParameter(name, v ?? DBNull.Value));
            return (object)name;
        }).ToArray();
        cmd.CommandText = string.Format(CultureInfo.InvariantCulture, sql.Format, names);
        using var reader = cmd.ExecuteReader();
        var result = new List<Dictionary<string, object?>>();
        while (reader.Read())
        {
            var row = new Dictionary<string, object?>();
            for (int i = 0; i < reader.FieldCount; i++)
            {
                object? value = reader.IsDBNull(i) ? null : reader.GetValue(i);
                if (value is DateTime dt && reader.GetName(i).EndsWith("Utc")) value = DateTime.SpecifyKind(dt, DateTimeKind.Utc);
                row[JsonNamingPolicy.CamelCase.ConvertName(reader.GetName(i))] = value;
            }
            result.Add(row);
        }
        return result;
    }
    public Dictionary<string, object?> One(FormattableString sql) => Rows(sql).FirstOrDefault() ?? throw new Problem(404, "Record unavailable");
    public long Next() => (long)One($"SELECT NEXT VALUE FOR dbo.Ids AS Id")["id"]!;
    public void Log(long tenant, long actor, string action, long target) => Write($"INSERT AuditLogs(TenantId,ActorId,EventType,TargetId) VALUES({tenant},{actor},{action},{target})");
}
public class Principal
{
    [System.ComponentModel.DataAnnotations.Key] public long UserId { get; set; }
    public required string NormalizedLogin { get; set; }
    public required string PasswordHash { get; set; }
    public bool IsActive { get; set; } = true;
    public bool IsAdmin { get; set; }
}
