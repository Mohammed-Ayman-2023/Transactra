using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Accounts;

public class TierEditForm
{
    [Range(1, 3)] public int TierId { get; set; }
    [Range(typeof(decimal), "0.01", "1000000")] public decimal Single { get; set; }
    [Range(typeof(decimal), "0.01", "1000000")] public decimal Daily { get; set; }
}
