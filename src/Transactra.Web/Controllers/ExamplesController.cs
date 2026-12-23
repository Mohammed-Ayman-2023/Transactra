using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Examples;

namespace Transactra.Web.Controllers;

public sealed class ExamplesController(IWebHostEnvironment environment) : ScreenController
{
    public IActionResult Index() => environment.IsDevelopment() ? View(new ExampleForm()) : NotFound();

    [HttpPost]
    public IActionResult Index(ExampleForm form)
    {
        if (!environment.IsDevelopment()) return NotFound();
        if (!ModelState.IsValid) return View(form);
        Success($"Accepted {form.Quantity} of {form.Label}.");
        return RedirectToAction(nameof(Index));
    }
}
