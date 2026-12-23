using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public sealed class FraudRuleEditForm
{
    public int Id { get; set; }
    [Required, RegularExpression("Low|Medium|High")] public string Severity { get; set; } = "";
    [Range(1, 10080)] public int WindowMinutes { get; set; }
    [Range(1, 100)] public int? ThresholdCount { get; set; }
    [Range(typeof(decimal), "1", "1000000")] public decimal? ThresholdAmount { get; set; }
    public bool Active { get; set; }
}
