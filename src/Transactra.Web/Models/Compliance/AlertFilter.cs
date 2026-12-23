using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public record AlertFilter(string? Severity, int? Rule, string? Status);
