using System.Data;
using MySqlConnector;

namespace Transactra.Web.Data;

// Mohammed (FR-01, FR-02, FR-15..FR-21, FR-30): every write goes through a stored procedure in sql/procedures/40_transfers.sql
public sealed record LoginRow(int UserId, string Email, string DisplayName, string PasswordHash, string Status, DateTime? LockoutEndAt, bool MustChangePassword, string Roles);
public sealed record OwnAccount(int AccountId, string AccountNumber, string AccountType, decimal Balance);
public sealed record HistoryRow(DateTime At, string ReferenceNo, string Description, string Counterparty, decimal SignedAmount, decimal BalanceAfter, string Status);
public sealed record ReceiptRow(string ReferenceNo, string TransferType, string FromAccount, string FromName, string ToAccount, string ToName, decimal Amount, string Status, string? RejectionCode, string? Description, DateTime RequestedAt, DateTime? CompletedAt);
public sealed record ReversibleRow(string ReferenceNo, DateTime At, string FromName, string ToName, decimal Amount, string? Description);

public sealed class TransfersRepository(Db db)
{
    public async Task<LoginRow?> FindLoginAsync(string email) => (await db.QueryAsync(
        """
        SELECT u.userId, u.email, u.displayName, u.passwordHash, u.status, u.lockoutEndAt, u.mustChangePassword,
               COALESCE(GROUP_CONCAT(r.name ORDER BY r.roleId SEPARATOR ','), '') AS roles
        FROM users u LEFT JOIN user_roles ur ON ur.userId = u.userId LEFT JOIN roles r ON r.roleId = ur.roleId
        WHERE u.email = LOWER(TRIM(@Email))
        GROUP BY u.userId, u.email, u.displayName, u.passwordHash, u.status, u.lockoutEndAt, u.mustChangePassword
        """,
        r => new LoginRow(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4),
            r.IsDBNull(5) ? null : r.GetDateTime(5), r.GetBoolean(6), r.GetString(7)),
        new MySqlParameter("@Email", email))).FirstOrDefault();

    public Task<ProcResult> RecordLoginAsync(int userId, bool success) =>
        db.ExecProcAsync("usp_RecordLoginResult", new MySqlParameter("@UserId", userId), new MySqlParameter("@Success", success));

    public Task<ProcResult> RegisterAsync(string email, string name, string hash) =>
        db.ExecProcAsync("usp_RegisterCustomer", new MySqlParameter("@Email", email), new MySqlParameter("@DisplayName", name),
            new MySqlParameter("@PasswordHash", hash), new MySqlParameter("@UserId", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public async Task<string?> GetHashAsync(int userId) => await db.ScalarAsync("SELECT passwordHash FROM users WHERE userId = @Id", new MySqlParameter("@Id", userId)) as string;

    public Task<ProcResult> SetPasswordAsync(int userId, string hash) =>
        db.ExecProcAsync("usp_ChangePassword", new MySqlParameter("@UserId", userId), new MySqlParameter("@NewPasswordHash", hash));

    public Task<List<OwnAccount>> OwnAccountsAsync(int userId) => db.QueryAsync(
        """
        SELECT a.accountId, a.accountNumber, a.accountType, a.balance
        FROM accounts a JOIN customers c ON c.customerId = a.customerId
        WHERE c.userId = @UserId AND a.status = 'Active' ORDER BY a.accountType, a.accountNumber
        """, r => new OwnAccount(r.GetInt32(0), r.GetString(1), r.GetString(2), r.GetDecimal(3)), new MySqlParameter("@UserId", userId));

    public async Task<string?> RecipientNameAsync(string number) => await db.ScalarAsync(
        """
        SELECT COALESCE(fn_MaskName(c.fullName), 'Transactra Bank') FROM accounts a LEFT JOIN customers c ON c.customerId = a.customerId
        WHERE a.accountNumber = @Number AND a.status = 'Active'
        """, new MySqlParameter("@Number", number)) as string;

    public Task<ProcResult> TransferAsync(int userId, int fromId, string toNumber, decimal amount, string? description, Guid key) =>
        db.ExecProcAsync("usp_TransferFunds", new MySqlParameter("@ActorUserId", userId), new MySqlParameter("@FromAccountId", fromId),
            new MySqlParameter("@ToAccountNumber", toNumber), new MySqlParameter("@Amount", MySqlDbType.Decimal) { Precision = 18, Scale = 2, Value = amount },
            new MySqlParameter("@Description", (object?)description ?? DBNull.Value), new MySqlParameter("@IdempotencyKey", key.ToString()),
            new MySqlParameter("@ReferenceNo", MySqlDbType.VarChar, 20) { Direction = ParameterDirection.Output },
            new MySqlParameter("@NewBalance", MySqlDbType.Decimal) { Precision = 18, Scale = 2, Direction = ParameterDirection.Output });

    public Task<List<HistoryRow>> HistoryAsync(int userId, int accountId, DateTime from, DateTime to) => db.QueryAsync(
        """
        SELECT le.postedAt, t.referenceNo, COALESCE(t.description, t.transferType),
               COALESCE(fn_MaskName(oc.fullName), 'Transactra Bank') AS counterparty,
               IF(le.entryType = 'Debit', -le.amount, le.amount), le.balanceAfter, t.status
        FROM ledger_entries le
        JOIN accounts a ON a.accountId = le.accountId JOIN customers c ON c.customerId = a.customerId
        JOIN transfers t ON t.transferId = le.transferId
        JOIN accounts oa ON oa.accountId = IF(le.entryType = 'Debit', t.destinationAccountId, t.sourceAccountId)
        LEFT JOIN customers oc ON oc.customerId = oa.customerId
        WHERE c.userId = @UserId AND le.accountId = @AccountId AND le.postedAt >= @From AND le.postedAt < @To + INTERVAL 1 DAY
        ORDER BY le.postedAt DESC, le.entryId DESC
        """, r => new HistoryRow(r.GetDateTime(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetDecimal(4), r.GetDecimal(5), r.GetString(6)),
        new MySqlParameter("@UserId", userId), new MySqlParameter("@AccountId", accountId),
        new MySqlParameter("@From", MySqlDbType.Date) { Value = from }, new MySqlParameter("@To", MySqlDbType.Date) { Value = to });

    public async Task<ReceiptRow?> ReceiptAsync(int userId, string reference) => (await db.QueryAsync(
        """
        SELECT t.referenceNo, t.transferType, sa.accountNumber, COALESCE(sc.fullName, 'Transactra Bank'), da.accountNumber,
               COALESCE(fn_MaskName(dc.fullName), 'Transactra Bank'), t.amount, t.status, t.rejectionCode, t.description, t.requestedAt, t.completedAt
        FROM transfers t
        JOIN accounts sa ON sa.accountId = t.sourceAccountId LEFT JOIN customers sc ON sc.customerId = sa.customerId
        JOIN accounts da ON da.accountId = t.destinationAccountId LEFT JOIN customers dc ON dc.customerId = da.customerId
        WHERE t.referenceNo = @Ref AND (sc.userId = @UserId OR dc.userId = @UserId)
        """, r => new ReceiptRow(r.GetString(0), r.GetString(1), r.GetString(2), r.GetString(3), r.GetString(4), r.GetString(5), r.GetDecimal(6),
            r.GetString(7), r.IsDBNull(8) ? null : r.GetString(8), r.IsDBNull(9) ? null : r.GetString(9), r.GetDateTime(10), r.IsDBNull(11) ? null : r.GetDateTime(11)),
        new MySqlParameter("@Ref", reference), new MySqlParameter("@UserId", userId))).FirstOrDefault();

    public Task<List<ReversibleRow>> ReversibleAsync(string? search) => db.QueryAsync(
        """
        SELECT t.referenceNo, t.completedAt, COALESCE(sc.fullName, 'Transactra Bank'), COALESCE(dc.fullName, 'Transactra Bank'), t.amount, t.description
        FROM transfers t
        JOIN accounts sa ON sa.accountId = t.sourceAccountId LEFT JOIN customers sc ON sc.customerId = sa.customerId
        JOIN accounts da ON da.accountId = t.destinationAccountId LEFT JOIN customers dc ON dc.customerId = da.customerId
        WHERE t.status = 'Completed' AND t.transferType = 'Internal'
          AND NOT EXISTS (SELECT 1 FROM transfers r WHERE r.reversalOfId = t.transferId)
          AND (@Search IS NULL OR t.referenceNo LIKE CONCAT('%', @Search, '%') OR sc.fullName LIKE CONCAT('%', @Search, '%'))
        ORDER BY t.completedAt DESC
        LIMIT 50
        """, r => new ReversibleRow(r.GetString(0), r.GetDateTime(1), r.GetString(2), r.GetString(3), r.GetDecimal(4), r.IsDBNull(5) ? null : r.GetString(5)),
        new MySqlParameter("@Search", (object?)search ?? DBNull.Value));

    public Task<ProcResult> ReverseAsync(int userId, string reference, string reason) =>
        db.ExecProcAsync("usp_ReverseTransfer", new MySqlParameter("@ActorUserId", userId), new MySqlParameter("@ReferenceNo", reference),
            new MySqlParameter("@Reason", reason), new MySqlParameter("@ReversalRef", MySqlDbType.VarChar, 20) { Direction = ParameterDirection.Output });

    public Task<ProcResult> GenerateAsync(int userId, int count) =>
        db.ExecProcAsync("usp_GenerateDemoData", new MySqlParameter("@ActorUserId", userId), new MySqlParameter("@Count", count),
            new MySqlParameter("@Created", MySqlDbType.Int32) { Direction = ParameterDirection.Output });

    public Task<List<(string Table, long Rows)>> TableCountsAsync() => db.QueryAsync(
        "CALL usp_TableRowCounts()", r => (r.GetString(0), Convert.ToInt64(r.GetValue(1))));
}
