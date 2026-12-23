using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class FraudRulesController(Db db) : ScreenController
{
    private readonly ComplianceRepository repository = new(db);
    private int Actor => User.GetUserId();

    public async Task<IActionResult> Index(int? id)
    {
        var rules = await repository.GetRulesAsync();
        var rule = rules.Find(r => r.Id == id) ?? rules[0];
        return await PageAsync(rules, new FraudRuleEditForm
        {
            Id = rule.Id, Severity = rule.Severity, WindowMinutes = rule.WindowMinutes,
            ThresholdAmount = rule.ThresholdAmount, ThresholdCount = rule.ThresholdCount, Active = rule.Active
        });
    }

    [HttpPost]
    public async Task<IActionResult> Edit(FraudRuleEditForm form)
    {
        var rules = await repository.GetRulesAsync();
        var rule = rules.Find(r => r.Id == form.Id);
        if (rule == null) return NotFound();
        if (rule.Id is 1 or 4 ? form.ThresholdAmount == null : form.ThresholdCount == null)
            ModelState.AddModelError(string.Empty, "Enter the threshold used by this rule.");
        if (form.ThresholdAmount is decimal amount && decimal.Round(amount, 2) != amount)
            ModelState.AddModelError(string.Empty, "Enter an amount with no more than two decimal places.");
        if (!ModelState.IsValid) return await PageAsync(rules, form);

        var result = await repository.UpdateRuleAsync(Actor, form);
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return await PageAsync(rules, form);
        }

        TempData["Success"] = $"Updated {rule.Name}.";
        return RedirectToAction(nameof(Index), new { id = form.Id });
    }

    private async Task<IActionResult> PageAsync(List<FraudRuleRow> rules, FraudRuleEditForm form)
    {
        ViewBag.Rules = rules;
        ViewBag.Counts = await repository.GetAlertCountsLast30DaysAsync();
        return View("Index", form);
    }
}
