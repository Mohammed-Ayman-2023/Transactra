using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Transfers;

namespace Transactra.Web.Controllers;

// Mohammed: FR-20 reversal by an administrator, with a reason, as a new opposite transfer
[Authorize(Roles = Roles.Administrator)]
public sealed class ReversalsController(TransfersRepository repo) : ScreenController
{
    public async Task<IActionResult> Index(string? search)
    {
        ViewBag.Search = search;
        return View(await repo.ReversibleAsync(string.IsNullOrWhiteSpace(search) ? null : search.Trim()));
    }

    [HttpPost]
    public async Task<IActionResult> Reverse(ReverseForm form)
    {
        if (!ModelState.IsValid) { Error("Give a reason of at least 10 characters."); return RedirectToAction(nameof(Index)); }
        var result = await repo.ReverseAsync(User.GetUserId(), form.ReferenceNo, form.Reason.Trim());
        if (result.Ok) Success($"Transfer {form.ReferenceNo} was reversed by {result.Outputs["@ReversalRef"]}.");
        else Error(TransferMessages.For(result.Code));
        return RedirectToAction(nameof(Index));
    }
}
