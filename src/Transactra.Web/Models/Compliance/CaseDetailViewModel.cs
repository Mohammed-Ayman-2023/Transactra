using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public record CaseDetailViewModel(CaseRow Case, List<AlertRow> Alerts,
    Dictionary<string, string> AccountStatuses, Dictionary<int, string> Analysts, int Actor);
