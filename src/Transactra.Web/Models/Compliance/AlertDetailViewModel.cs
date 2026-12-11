using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public record AlertDetailViewModel(AlertRow Alert, FraudRuleRow Rule, string? CaseNumber = null);
