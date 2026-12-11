using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Accounts;

public record TierRow(int Id, decimal Single, decimal Daily);
public record TiersViewModel(List<TierRow> Tiers, List<CustomerSearchRow> Customers);
