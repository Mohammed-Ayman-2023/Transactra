using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "ComplianceAnalyst")]
public sealed class CasesController : DemoController
{
    private ComplianceSamples Data => Samples(ComplianceSamples.Create);
    private Dictionary<int, string> Analysts => Samples(UsersSamples.Create).Users
        .Where(u => u.Active && u.Roles.Contains("ComplianceAnalyst")).ToDictionary(u => u.Id, u => u.Name);

    public IActionResult Index()
    {
        var data = Data;
        ViewBag.Analysts = Analysts;
        ViewBag.Counts = data.Alerts.Where(a => a.CaseId != null).GroupBy(a => a.CaseId!.Value)
            .ToDictionary(g => g.Key, g => g.Count());
        return View(data.Cases.OrderBy(c => c.Finished).ThenBy(c => c.Opened).ToList());
    }

    public IActionResult Details(int id)
    {
        var data = Data;
        return data.Cases.Find(c => c.Id == id) is { } row ? Page(data, row) : NotFound();
    }

    [HttpPost]
    public IActionResult Create(CreateCaseForm form)
    {
        var data = Data;
        var alert = data.Alerts.Find(a => a.Id == form.AlertId);
        if (alert == null) return NotFound();
        if (alert.Status == "Closed" || alert.CaseId != null) return Conflict("Choose an unassigned open alert.");
        if (!ModelState.IsValid)
            return View("~/Views/Alerts/Details.cshtml", new AlertDetailViewModel(alert, data.Rules.Single(r => r.Id == alert.RuleId)));
        var now = Display.Now;
        var id = data.Cases.Max(c => c.Id) + 1;
        var row = new CaseRow
        {
            Id = id, Number = $"CASE-{now.Year}-{id:0000}", Title = form.Title.Trim(),
            Priority = alert.Severity, Assignee = Actor, Opened = now
        };
        Note(row, "AlertLinked", "Linked the originating alert.");
        data.Cases.Add(row);
        alert.CaseId = id;
        alert.Status = "UnderReview";
        return Finish(data, row, "Case opened.");
    }

    [HttpPost]
    public IActionResult AddNote(AddNoteForm form)
    {
        var data = Data;
        var row = data.Cases.Find(c => c.Id == form.Id);
        if (row == null) return NotFound();
        if (!ModelState.IsValid) return Page(data, row);
        Note(row, "Note", form.Note.Trim());
        return Finish(data, row, "Note added to the timeline.");
    }

    [HttpPost]
    public IActionResult Reassign(int id, int analyst)
    {
        var data = Data;
        var row = data.Cases.Find(c => c.Id == id);
        if (row == null) return NotFound();
        if (row.Finished) return Conflict("This case has a final decision.");
        if (!Analysts.TryGetValue(analyst, out var name)) ProblemWith("Choose an active compliance analyst.");
        if (!ModelState.IsValid) return Page(data, row);
        row.Assignee = analyst;
        Note(row, "Reassigned", $"Assigned to {name}.");
        return Finish(data, row, "Case reassigned.");
    }

    [HttpPost]
    public IActionResult ChangeStatus(ChangeCaseStatusForm form)
    {
        var data = Data;
        var row = data.Cases.Find(c => c.Id == form.Id);
        if (row == null) return NotFound();
        if (row.Finished) return Conflict("This case has a final decision.");
        bool complete = form.Status is "Cleared" or "Closed";
        if (complete && (form.Resolution?.Trim().Length ?? 0) < 20)
            ProblemWith("A resolution of at least 20 characters is required when clearing or closing a case.");
        if (!ModelState.IsValid) return Page(data, row);
        Note(row, form.Status == "Escalated" ? "Escalation" : "StatusChange", $"{row.Status} → {form.Status}");
        row.Status = form.Status;
        if (complete)
        {
            row.Resolution = form.Resolution!.Trim();
            foreach (var alert in data.Alerts.Where(a => a.CaseId == row.Id && a.Status != "Closed"))
            {
                alert.Status = "Closed";
                alert.Disposition = form.Status == "Cleared" ? "FalsePositive" : "Suspicious";
                alert.Reason = row.Resolution;
            }
        }
        return Finish(data, row, "Case status updated.");
    }

    [HttpPost]
    public IActionResult FreezeAccount(int id, string account, string? reason)
    {
        var data = Data;
        var row = data.Cases.Find(c => c.Id == id);
        if (row == null) return NotFound();
        if (row.Finished || row.Assignee != Actor) return Forbid();
        var accounts = Samples(AccountsSamples.Create);
        var selected = accounts.Accounts.Find(a => a.Number == account);
        if (selected?.Status != "Active" || !data.Alerts.Any(a => a.CaseId == id && a.Account == account))
            ProblemWith("Select an active account linked to this case.");
        if (reason?.Trim().Length is not (>= 10 and <= 500)) ProblemWith("Enter a reason of 10–500 characters.");
        if (!ModelState.IsValid) return Page(data, row);
        selected!.Status = "Frozen";
        selected.StatusReason = reason!.Trim();
        Save(accounts);
        Note(row, "AccountFrozen", $"{account} frozen. {selected.StatusReason}");
        return Finish(data, row, "Froze the linked account.");
    }

    private void Note(CaseRow row, string kind, string text) =>
        row.Notes.Add(new(Display.Now, Analysts.GetValueOrDefault(Actor, User.Identity?.Name ?? "Analyst"), kind, text));

    private IActionResult Page(ComplianceSamples data, CaseRow row) => View("Details", new CaseDetailViewModel(row,
        data.Alerts.Where(a => a.CaseId == row.Id).ToList(),
        Samples(AccountsSamples.Create).Accounts.ToDictionary(a => a.Number, a => a.Status), Analysts, Actor));

    private IActionResult Finish(ComplianceSamples data, CaseRow row, string message)
    {
        Save(data);
        Success(message);
        return RedirectToAction(nameof(Details), new { id = row.Id });
    }
}
