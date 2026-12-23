using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Accounts;

public class DepositForm
{
    [Required] public string Number { get; set; } = "";
    [Range(typeof(decimal), "0.01", "1000000")] public decimal Amount { get; set; }
    [Required, StringLength(140)] public string Description { get; set; } = "Salary (synthetic)";
    public Guid IdempotencyKey { get; set; }
}
public record DepositReceipt(int Actor, string Number, decimal Amount, string Description, string Reference);
