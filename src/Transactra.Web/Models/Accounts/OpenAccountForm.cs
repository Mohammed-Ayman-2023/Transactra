using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Accounts;
public class OpenAccountForm
{
    [Range(1,int.MaxValue)] public int CustomerId {get;set;}
    [Required,RegularExpression("Checking|Savings|Wallet")] public string Type {get;set;}="Checking";
    [Range(typeof(decimal),"0","5000")] public decimal Overdraft {get;set;}
    [StringLength(20)] public string? Interest {get;set;}
    [Range(typeof(decimal),"0.01","1000000")] public decimal WalletMax {get;set;}=50000;
}
