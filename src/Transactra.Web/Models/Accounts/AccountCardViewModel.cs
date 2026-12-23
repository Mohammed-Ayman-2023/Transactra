using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Accounts;
public class AccountCardViewModel
{
    public string Number {get;set;}="";
    public int CustomerId {get;set;}
    public string Type {get;set;}="Checking";
    public string Status {get;set;}="Active";
    public decimal Balance {get;set;}
    public decimal Overdraft {get;set;}
    public string? Interest {get;set;}
    public decimal WalletMax {get;set;}=50000;
    public bool OpenAlert {get;set;}
    public string? StatusReason {get;set;}
    public List<AccountActivity> Activity {get;set;}=[];
    public decimal Available => Status=="Active"?Balance+Overdraft:0;
    public decimal? RemainingToday {get;set;}
    public int? RemainingWithdrawals {get;set;}
    public decimal UsedToday => Activity.Where(a=>a.Outgoing && DateOnly.FromDateTime(a.When)==Display.Today).Sum(a=>a.Amount);
    public int WithdrawalsLeft => RemainingWithdrawals ?? Math.Max(0,6-Activity.Count(a=>a.Outgoing && a.When.Year==Display.Today.Year && a.When.Month==Display.Today.Month));
}
public record AccountActivity(string Reference, DateTime When,string Description,decimal Amount,bool Outgoing);
