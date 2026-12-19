using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class ReconciliationController(Db db) : ScreenController
{
    private readonly ReportsRepository repository = new(db);
    private int Actor => User.GetUserId();

    public async Task<IActionResult> Index() => View(await repository.GetReconciliationRunsAsync());

    public async Task<IActionResult> Details(int runId) =>
        await repository.GetReconciliationRunAsync(runId) is { } run ? View(run) : NotFound();

    [HttpPost]
    public async Task<IActionResult> Run()
    {
        var result = await repository.RunReconciliationAsync(Actor);
        if (!result.Ok)
        {
            TempData["Error"] = ResultMessages.For(result.Code);
            return RedirectToAction(nameof(Index));
        }

        var runId = (int)result.Outputs["@RunId"]!;
        TempData["Success"] = "Reconciliation checks completed.";
        return RedirectToAction(nameof(Details), new { runId });
    }
}
