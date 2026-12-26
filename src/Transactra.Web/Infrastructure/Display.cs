using System.Globalization;

namespace Transactra.Web.Infrastructure;

public static class Display
{
    public static System.DateTime Now => TimeZoneInfo.ConvertTimeBySystemTimeZoneId(System.DateTime.UtcNow, "Egypt Standard Time");
    public static DateOnly Today => DateOnly.FromDateTime(Now);
    /// <summary>The current organization's currency code (chosen at sign-up).</summary>
    public static string Currency => Transactra.Web.Platform.TenantContext.Current?.Currency ?? "EGP";
    public static string Money(decimal value) => value.ToString("N2", CultureInfo.InvariantCulture) + " " + Currency;
    public static string SignedMoney(decimal value) => (value > 0 ? "+" : "") + Money(value);
    public static string Date(DateOnly value) => value.ToString("dd MMM yyyy", CultureInfo.InvariantCulture);
    public static string DateTime(System.DateTime value) => value.ToString("dd MMM yyyy HH:mm", CultureInfo.InvariantCulture);
    public static string MaskAccount(string account) => account.Length >= 4 ? "•••• " + account[^4..] : "••••";
    public static string Badge(string status) => status switch
    {
        "Active" or "Approved" or "Pass" or "Completed" => "badge text-bg-success",
        "Frozen" or "Returned" or "UnderReview" => "badge text-bg-warning",
        "Rejected" or "Failed" => "badge text-bg-danger",
        _ => "badge text-bg-secondary"
    };
}
