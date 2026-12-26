using Microsoft.AspNetCore.Mvc;

namespace Transactra.Web.Infrastructure;

public abstract class ScreenController : Controller
{
    protected void Success(string message) => TempData["Success"] = message;
    protected void Error(string message) => TempData["Error"] = message;
    protected void ErrorFor(string resultCode) => Error(ResultMessages.For(resultCode));
}
