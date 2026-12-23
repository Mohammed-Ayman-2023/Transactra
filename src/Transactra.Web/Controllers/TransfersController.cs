using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Transfers;

namespace Transactra.Web.Controllers;

// Mohammed: FR-15 send form, FR-16 validation (in usp_TransferFunds), FR-17/18 atomic double entry,
// FR-19 idempotency (key generated with the form, survives double-clicks and refresh), FR-21 history + receipt
[Authorize(Roles = Roles.Customer)]
public sealed class TransfersController(TransfersRepository repo) : ScreenController
{
    public async Task<IActionResult> Send()
    {
        ViewBag.Accounts = await repo.OwnAccountsAsync(User.GetUserId());
        return View(new SendMoneyForm());
    }

    // step 1 -> confirmation page (nothing is written yet)
    [HttpPost]
    public async Task<IActionResult> Confirm(SendMoneyForm form)
    {
        var accounts = await repo.OwnAccountsAsync(User.GetUserId());
        ViewBag.Accounts = accounts;
        if (!ModelState.IsValid) return View("Send", form);
        form.RecipientName = await repo.RecipientNameAsync(form.ToAccountNumber);
        if (form.RecipientName is null) { ModelState.AddModelError(nameof(form.ToAccountNumber), "No active account has this number."); return View("Send", form); }
        if (accounts.All(a => a.AccountId != form.FromAccountId)) return Forbid();
        return View(form);
    }

    // step 2 -> the stored procedure does everything in one transaction
    [HttpPost]
    public async Task<IActionResult> Execute(SendMoneyForm form)
    {
        if (!ModelState.IsValid) return RedirectToAction(nameof(Send));
        var result = await repo.TransferAsync(User.GetUserId(), form.FromAccountId!.Value, form.ToAccountNumber, form.Amount!.Value, form.Description, form.IdempotencyKey);
        var reference = result.Outputs["@ReferenceNo"] as string;
        if (result.Code == "ALREADY_PROCESSED") Success($"Already processed: transfer {reference} was completed earlier with this request, so no money moved twice.");
        else if (result.Ok || result.Code == "DUPLICATE_REQUEST") Success($"Transfer {reference} completed. New balance: {Display.Money((decimal)(result.Outputs["@NewBalance"] ?? 0m))}.");
        else Error(TransferMessages.For(result.Code));
        return reference is null ? RedirectToAction(nameof(Send)) : RedirectToAction(nameof(Receipt), new { id = reference });
    }

    public async Task<IActionResult> History(int? accountId, DateTime? from, DateTime? to)
    {
        var accounts = await repo.OwnAccountsAsync(User.GetUserId());
        ViewBag.Accounts = accounts;
        var account = accountId ?? accounts.FirstOrDefault()?.AccountId;
        ViewBag.AccountId = account; ViewBag.From = from ?? Display.Now.Date.AddDays(-60); ViewBag.To = to ?? Display.Now.Date;
        if (account is null) return View(new List<HistoryRow>());
        return View(await repo.HistoryAsync(User.GetUserId(), account.Value, (DateTime)ViewBag.From, (DateTime)ViewBag.To));
    }

    public async Task<IActionResult> Receipt(string id)
    {
        var receipt = await repo.ReceiptAsync(User.GetUserId(), id);
        return receipt is null ? NotFound() : View(receipt);
    }
}

public static class TransferMessages
{
    public static string For(string code) => code switch
    {
        "INSUFFICIENT_FUNDS" => "The transfer was rejected: insufficient funds.",
        "LIMIT_SINGLE_EXCEEDED" => "The transfer was rejected: it is above your tier's single-transfer limit.",
        "LIMIT_DAILY_EXCEEDED" => "The transfer was rejected: it would exceed your tier's daily limit.",
        "SAVINGS_WITHDRAWAL_LIMIT" => "The transfer was rejected: the savings monthly withdrawal limit is reached.",
        "WALLET_LIMIT_EXCEEDED" => "The transfer was rejected: the recipient wallet would exceed its maximum balance.",
        "RECIPIENT_NOT_FOUND" => "No account has this number.",
        "RECIPIENT_NOT_ACTIVE" => "The recipient account is not active.",
        "ACCOUNT_NOT_ACTIVE" => "Your account is not active.",
        "SAME_ACCOUNT" => "Choose a different recipient account.",
        "NOT_ACCOUNT_OWNER" => "You can only send money from your own accounts.",
        "IDEMPOTENCY_CONFLICT" => "This request was already used with different details. Start a new transfer.",
        "NOT_REVERSIBLE" => "Only a completed transfer that was not reversed yet can be reversed.",
        "TRANSFER_NOT_FOUND" => "No transfer has this reference.",
        "REASON_REQUIRED" => "Give a reason of at least 10 characters.",
        _ => ResultMessages.For(code)
    };
}
