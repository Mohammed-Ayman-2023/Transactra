using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;

// Mohammed: FR-30 generate synthetic transfers (through usp_TransferFunds) and show row counts per table
[Authorize(Roles = Roles.Administrator)]
public sealed class DemoDataController(TransfersRepository repo) : ScreenController
{
    public async Task<IActionResult> Index() => View(await repo.TableCountsAsync());

    [HttpPost]
    public async Task<IActionResult> Generate(int count)
    {
        var result = await repo.GenerateAsync(User.GetUserId(), count);
        if (result.Ok) Success($"{result.Outputs["@Created"]} synthetic transfers were created.");
        else Error("Choose a number between 1 and 200.");
        return RedirectToAction(nameof(Index));
    }
}
