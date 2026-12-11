using Transactra.Web.Models.Accounts;
using Transactra.Web.Models.Onboarding;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.SampleData;

public class AccountsSamples
{
    public List<AccountCardViewModel> Accounts { get; set; } = [];
    public static AccountsSamples Create()
    {
        var checking = new AccountCardViewModel { Number = "100000000002", CustomerId = 1, Balance = 7350, Overdraft = 500 };
        checking.Activity.AddRange([
            new("TRX-DEMO-005",Display.Now.AddHours(-2),"Groceries",150,true),
            new("TRX-DEMO-004",Display.Now.AddDays(-1),"Synthetic salary",4000,false),
            new("TRX-DEMO-003",Display.Now.AddDays(-2),"Books",250,true),
            new("TRX-DEMO-002",Display.Now.AddDays(-3),"Fictional refund",100,false),
            new("TRX-DEMO-001",Display.Now.AddDays(-4),"Opening deposit",3650,false)]);
        return new()
        {
            Accounts = [checking,new(){Number="200000000036",CustomerId=1,Type="Savings",Interest="Synthetic 3%"},
            new(){Number="100000000003",CustomerId=2,Balance=3200},new(){Number="100000000004",CustomerId=3,Status="Frozen"}]
        };
    }
    public List<CustomerSearchRow> Customers(OnboardingSamples data) => data.Applications.GroupBy(a => a.UserId).Select(g => g.Last()).Select(a =>
        new CustomerSearchRow(a.Id, a.Form.FullName, a.Form.FullName.ToLowerInvariant().Replace(' ', '.') + "@transactra.local", a.Form.Phone, a.Form.City,
        a.Status == "Approved" ? "Active" : a.Status == "Rejected" ? "Rejected" : "Pending", a.RiskLevel, a.TierId)).ToList();
    public CustomerProfileViewModel Profile(CustomerSearchRow customer)
    {
        var limits = Limits(customer.Tier);
        return new(customer, Accounts.Where(a => a.CustomerId == customer.Id).ToList(), limits.Single, limits.Daily);
    }
    public Dictionary<Guid, DepositReceipt> Deposits { get; set; } = [];
    public List<TierRow> Tiers { get; set; } = [new(1, 5000, 10000), new(2, 20000, 50000), new(3, 100000, 250000)];
    public (decimal Single, decimal Daily) Limits(int? tier) => Tiers.Find(t => t.Id == tier) is { } t ? (t.Single, t.Daily) : (0, 0);
}
