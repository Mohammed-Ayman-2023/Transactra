using System.Data;
using Microsoft.Data.SqlClient;
using Transactra.Web.Models.Accounts;
using static Transactra.Web.Data.OnboardingRepository;

namespace Transactra.Web.Data;

public sealed class AccountsRepository(Db db)
{
    public Task<List<CustomerSearchRow>> SearchAsync(int actor, string? term = null) =>
        ReadAsync(actor, "Customers", Customer, term: term?.Trim());

    public async Task<CustomerProfileViewModel?> ProfileAsync(int actor, int? customerId = null)
    {
        var profile = (await ReadAsync(actor, "Profile", r => new CustomerProfileViewModel(Customer(r), [],
            r.IsDBNull(8) ? 0 : r.GetDecimal(8), r.IsDBNull(9) ? 0 : r.GetDecimal(9)), customerId)).SingleOrDefault();
        if (profile == null) return null;
        var accounts = await ReadAsync(actor, "Accounts", r => new AccountCardViewModel
        {
            Number = r.GetString(1), CustomerId = r.GetInt32(2), Type = r.GetString(3), Status = r.GetString(4),
            Balance = r.GetDecimal(5), Overdraft = r.GetDecimal(6), Interest = String(r, 7),
            WalletMax = r.IsDBNull(8) ? 0 : r.GetDecimal(8), RemainingToday = r.GetDecimal(9),
            RemainingWithdrawals = r.GetInt32(10)
        }, profile.Customer.Id);
        foreach (var account in accounts)
        {
            account.Activity = await ActivityAsync(actor, account.Number, history: false);
            profile.Accounts.Add(account);
        }
        return profile;
    }

    public Task<List<AccountActivity>> ActivityAsync(int actor, string number, bool history) =>
        ReadAsync(actor, history ? "History" : "Activity", r => new AccountActivity(
            r.GetString(0), r.GetDateTime(1), r.GetString(2), r.GetDecimal(3), r.GetBoolean(4)), number: number);

    public Task<List<TierRow>> TiersAsync(int actor) => ReadAsync(actor, "Tiers",
        r => new TierRow(r.GetByte(0), r.GetDecimal(1), r.GetDecimal(2)));

    public Task<List<AccountOption>> OptionsAsync(int actor, string? number = null) => ReadAsync(actor, "Options",
        r => new AccountOption(r.GetInt32(0),r.GetString(1),r.GetInt32(2),r.GetString(3),r.GetString(4),r.GetString(5)), number: number);

    public Task<ProcResult> OpenAsync(int actor, OpenAccountForm form) => db.ExecProcAsync("dbo.usp_OpenAccount",
        Actor(actor), Parameter("@CustomerId", SqlDbType.Int, form.CustomerId), Parameter("@AccountType", SqlDbType.VarChar, form.Type, 8),
        Money("@OverdraftLimit", form.Overdraft), Parameter("@InterestRateLabel", SqlDbType.NVarChar, form.Interest, 20),
        Money("@MaxBalance", form.WalletMax), new SqlParameter("@AccountNumber", SqlDbType.Char, 12) { Direction = ParameterDirection.Output });

    public Task<ProcResult> ChangeStatusAsync(int actor, int id, string status, string reason) => db.ExecProcAsync("dbo.usp_ChangeAccountStatus",
        Actor(actor), Parameter("@AccountId", SqlDbType.Int, id), Parameter("@NewStatus", SqlDbType.VarChar, status, 6),
        Parameter("@Reason", SqlDbType.NVarChar, reason, 500));

    public Task<ProcResult> DepositAsync(int actor, int id, DepositForm form) => db.ExecProcAsync("dbo.usp_RecordDeposit",
        Actor(actor), Parameter("@AccountId", SqlDbType.Int, id), Money("@Amount", form.Amount),
        Parameter("@Description", SqlDbType.NVarChar, form.Description, 140), Parameter("@IdempotencyKey", SqlDbType.UniqueIdentifier, form.IdempotencyKey),
        new SqlParameter("@ReferenceNo", SqlDbType.VarChar, 20) { Direction = ParameterDirection.Output });

    public Task<ProcResult> UpdateTierAsync(int actor, TierEditForm form) => db.ExecProcAsync("dbo.usp_UpdateTier",
        Actor(actor), Parameter("@TierId", SqlDbType.TinyInt, form.TierId), Money("@MaxSingle", form.Single), Money("@DailyLimit", form.Daily));

    public Task<ProcResult> ChangeTierAsync(int actor, ChangeCustomerTierForm form) => db.ExecProcAsync("dbo.usp_ChangeCustomerTier",
        Actor(actor), Parameter("@CustomerId", SqlDbType.Int, form.CustomerId), Parameter("@TierId", SqlDbType.TinyInt, form.TierId),
        Parameter("@Reason", SqlDbType.NVarChar, form.Reason, 500));

    private Task<List<T>> ReadAsync<T>(int actor, string part, Func<SqlDataReader,T> map,
        int? customerId = null, string? term = null, string? number = null) =>
        db.QueryAsync("EXEC dbo.usp_ReadAccounts @ActorUserId,@Part,@CustomerId,@Term,@Number", map,
            Actor(actor), Parameter("@Part",SqlDbType.VarChar,part,12),
            Parameter("@CustomerId",SqlDbType.Int,customerId), Parameter("@Term",SqlDbType.NVarChar,term,256),
            Parameter("@Number",SqlDbType.Char,number,12));

    private static SqlParameter Money(string name, decimal amount) =>
        new(name, SqlDbType.Decimal) { Precision = 18, Scale = 2, Value = amount };

    private static CustomerSearchRow Customer(SqlDataReader r) => new(r.GetInt32(0), r.GetString(1), r.GetString(2),
        r.GetString(3), r.GetString(4), r.GetString(5), String(r, 6), r.IsDBNull(7) ? null : r.GetByte(7));
}

public sealed record AccountOption(int Id, string Number, int CustomerId, string Customer, string Type, string Status);
