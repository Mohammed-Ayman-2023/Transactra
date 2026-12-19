using System.Security.Claims;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;

namespace Transactra.Web.Infrastructure;

public abstract class DemoController : ScreenController
{
    protected int Actor => User.GetUserId();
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
}
