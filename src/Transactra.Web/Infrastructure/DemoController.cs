using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;

namespace Transactra.Web.Infrastructure;

public abstract class DemoController : Controller
{
    protected int Actor => int.Parse(User.FindFirstValue(ClaimTypes.NameIdentifier)!);
    protected T Samples<T>(Func<T> create) where T : class
    {
        if (HttpContext.Session.GetString(typeof(T).FullName!) is string json)
            return JsonSerializer.Deserialize<T>(json)!;
        var samples = create();
        Save(samples);
        return samples;
    }
    protected void Save<T>(T samples) where T : class
        => HttpContext.Session.SetString(typeof(T).FullName!, JsonSerializer.Serialize(samples));
    protected void ProblemWith(string message) => ModelState.AddModelError("", message);
    protected void Success(string message) => TempData["Success"] = message;
}
public static class Display
{
    public static DateTime Now => TimeZoneInfo.ConvertTimeBySystemTimeZoneId(DateTime.UtcNow, "Egypt Standard Time");
    public static DateOnly Today => DateOnly.FromDateTime(Now);
    public static string Money(decimal value) => value.ToString("N2", System.Globalization.CultureInfo.InvariantCulture) + " EGP";
}
