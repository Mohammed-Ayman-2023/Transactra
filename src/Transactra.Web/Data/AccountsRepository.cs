using System.Data;
using MySqlConnector;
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

    public Task<ProcResult> OpenAsync(int actor, OpenAccountForm form) => db.ExecProcAsync("usp_OpenAccount",
        Actor(actor), Parameter("@CustomerId", MySqlDbType.Int32, form.CustomerId), Parameter("@AccountType", MySqlDbType.VarChar, form.Type, 8),
        Money("@OverdraftLimit", form.Overdraft), Parameter("@InterestRateLabel", MySqlDbType.VarChar, form.Interest, 20),
        Money("@MaxBalance", form.WalletMax), new MySqlParameter("@AccountNumber", MySqlDbType.VarChar, 12) { Direction = ParameterDirection.Output });

    public Task<ProcResult> ChangeStatusAsync(int actor, int id, string status, string reason) => db.ExecProcAsync("usp_ChangeAccountStatus",
        Actor(actor), Parameter("@AccountId", MySqlDbType.Int32, id), Parameter("@NewStatus", MySqlDbType.VarChar, status, 6),
        Parameter("@Reason", MySqlDbType.VarChar, reason, 500));

    public Task<ProcResult> DepositAsync(int actor, int id, DepositForm form) => db.ExecProcAsync("usp_RecordDeposit",
        Actor(actor), Parameter("@AccountId", MySqlDbType.Int32, id), Money("@Amount", form.Amount),
        Parameter("@Description", MySqlDbType.VarChar, form.Description, 140), Parameter("@IdempotencyKey", MySqlDbType.Guid, form.IdempotencyKey),
        new MySqlParameter("@ReferenceNo", MySqlDbType.VarChar, 20) { Direction = ParameterDirection.Output });

    public Task<ProcResult> UpdateTierAsync(int actor, TierEditForm form) => db.ExecProcAsync("usp_UpdateTier",
        Actor(actor), Parameter("@TierId", MySqlDbType.Byte, form.TierId), Money("@MaxSingle", form.Single), Money("@DailyLimit", form.Daily));

    public Task<ProcResult> ChangeTierAsync(int actor, ChangeCustomerTierForm form) => db.ExecProcAsync("usp_ChangeCustomerTier",
        Actor(actor), Parameter("@CustomerId", MySqlDbType.Int32, form.CustomerId), Parameter("@TierId", MySqlDbType.Byte, form.TierId),
        Parameter("@Reason", MySqlDbType.VarChar, form.Reason, 500));

    private Task<List<T>> ReadAsync<T>(int actor, string part, Func<MySqlDataReader,T> map,
        int? customerId = null, string? term = null, string? number = null) =>
        db.QueryAsync("CALL usp_ReadAccounts(@ActorUserId, @Part, @CustomerId, @Term, @Number)", map,
            Actor(actor), Parameter("@Part",MySqlDbType.VarChar,part,12),
            Parameter("@CustomerId",MySqlDbType.Int32,customerId), Parameter("@Term",MySqlDbType.VarChar,term,256),
            Parameter("@Number",MySqlDbType.VarChar,number,12));

    private static MySqlParameter Money(string name, decimal amount) =>
        new(name, MySqlDbType.Decimal) { Precision = 18, Scale = 2, Value = amount };

    private static CustomerSearchRow Customer(MySqlDataReader r) => new(r.GetInt32(0), r.GetString(1), r.GetString(2),
        r.GetString(3), r.GetString(4), r.GetString(5), String(r, 6), r.IsDBNull(7) ? null : r.GetByte(7));
}

public sealed record AccountOption(int Id, string Number, int CustomerId, string Customer, string Type, string Status);
