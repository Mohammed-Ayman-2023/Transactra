using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Accounts;

public class ChangeCustomerTierForm
{
    [Range(1, int.MaxValue)] public int CustomerId { get; set; }
    [Range(1, 3)] public int TierId { get; set; }
    [Required, StringLength(500, MinimumLength = 10)] public string Reason { get; set; } = "";
}
