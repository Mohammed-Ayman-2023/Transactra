namespace Transactra.Web.Models.Reports;

public record AuditFilter(DateOnly? From, DateOnly? To, string? Actor, string? Entity, string? Action, string? Outcome);
