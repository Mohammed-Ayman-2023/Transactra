using System.Globalization;
using System.Security.Claims;

namespace Transactra.Web.Infrastructure;

public static class Roles
{
    public const string Customer = "Customer";
    public const string OperationsOfficer = "OperationsOfficer";
    public const string ComplianceAnalyst = "ComplianceAnalyst";
    public const string Administrator = "Administrator";
    public const string Staff = OperationsOfficer + "," + ComplianceAnalyst + "," + Administrator;

    public static int GetUserId(this ClaimsPrincipal user) =>
        int.Parse(user.FindFirstValue(ClaimTypes.NameIdentifier)!, CultureInfo.InvariantCulture);

    public static string GetDisplayName(this ClaimsPrincipal user) => user.Identity?.Name ?? "";
}
