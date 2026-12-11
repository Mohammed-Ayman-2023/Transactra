using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Compliance;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator")]
public sealed class FraudRulesController : DemoController
{
    private ComplianceSamples Data => Samples(ComplianceSamples.Create);

    public IActionResult Index(int? id)
    {
        var data = Data;
        var rule = data.Rules.Find(r => r.Id == id) ?? data.Rules[0];
        return Page(data, new FraudRuleEditForm
        {
            Id = rule.Id, Severity = rule.Severity, WindowMinutes = rule.WindowMinutes,
            ThresholdAmount = rule.ThresholdAmount, ThresholdCount = rule.ThresholdCount, Active = rule.Active
        });
    }

    [HttpPost]
    public IActionResult Edit(FraudRuleEditForm form)
    {
        var data = Data;
        int index = data.Rules.FindIndex(r => r.Id == form.Id);
        if (index < 0) return NotFound();
        var rule = data.Rules[index];
        if (rule.Id is 1 or 4 ? form.ThresholdAmount == null : form.ThresholdCount == null)
            ProblemWith("Enter the threshold used by this rule.");
        if (form.ThresholdAmount is decimal amount && decimal.Round(amount, 2) != amount)
            ProblemWith("Enter an amount with no more than two decimal places.");
        if (!ModelState.IsValid) return Page(data, form);

        data.Rules[index] = rule with
        {
            Severity = form.Severity, WindowMinutes = form.WindowMinutes, Active = form.Active,
            ThresholdAmount = form.ThresholdAmount, ThresholdCount = form.ThresholdCount
        };
        Save(data);
        Success($"Updated {rule.Name}.");
        return RedirectToAction(nameof(Index), new { id = form.Id });
    }

    private IActionResult Page(ComplianceSamples data, FraudRuleEditForm form)
    {
        ViewBag.Rules = data.Rules;
        ViewBag.Counts = data.Alerts.Where(a => a.Created >= Display.Now.AddDays(-30))
            .GroupBy(a => a.RuleId).ToDictionary(g => g.Key, g => g.Count());
        return View("Index", form);
    }
}
