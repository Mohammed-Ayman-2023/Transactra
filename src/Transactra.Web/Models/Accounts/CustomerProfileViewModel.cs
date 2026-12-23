using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Accounts;
public record CustomerProfileViewModel(CustomerSearchRow Customer,List<AccountCardViewModel> Accounts,decimal SingleLimit,decimal DailyLimit);
