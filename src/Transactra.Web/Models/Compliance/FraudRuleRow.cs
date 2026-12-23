using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public record FraudRuleRow(int Id, string Code, string Name, string Description, string Severity, int WindowMinutes, int? ThresholdCount, decimal? ThresholdAmount, bool Active);
