namespace Transactra.Web.Models.Reports;

public record AuditRow(DateTime When, string Actor, string Action, string EntityType, string Entity, string Outcome, string Details);
