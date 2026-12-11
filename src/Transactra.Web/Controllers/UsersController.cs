using System.Security.Cryptography;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Users;
using Transactra.Web.SampleData;

namespace Transactra.Web.Controllers;

[Authorize(Roles = "Administrator")]
public sealed class UsersController : DemoController
{
    private UsersSamples Data => Samples(UsersSamples.Create);
    private string PasswordKey => $"DemoStaffPassword:{Actor}";

    public IActionResult Index(UserFilter filter)
    {
        ViewBag.Filter = filter;
        ViewBag.TemporaryPassword = HttpContext.Session.GetString(PasswordKey);
        HttpContext.Session.Remove(PasswordKey);
        var query = filter.Query?.Trim() ?? "";
        return View(Data.Users.Where(u =>
            (u.Name.Contains(query, StringComparison.OrdinalIgnoreCase) || u.Email.Contains(query, StringComparison.OrdinalIgnoreCase))
            && (filter.Role == null || u.Roles.Contains(filter.Role))
            && (filter.Status == null || filter.Status == (u.Active ? "Active" : "Inactive")))
            .OrderBy(u => u.Name).ToList());
    }

    public IActionResult Create() => View(new CreateStaffForm());

    [HttpPost]
    public IActionResult Create(CreateStaffForm form)
    {
        var data = Data;
        var email = form.Email?.Trim().ToLowerInvariant() ?? "";
        ValidateRoles(form.Roles);
        if (data.Users.Any(u => u.Email == email)) ProblemWith("That email is already registered.");
        if (!ModelState.IsValid) return View(form);
        data.Users.Add(new UserRow
        {
            Id = data.Users.Max(u => u.Id) + 1, Name = form.Name.Trim(), Email = email,
            Roles = form.Roles.Distinct().ToArray(), MustChangePassword = true
        });
        Save(data);
        HttpContext.Session.SetString(PasswordKey, Convert.ToHexString(RandomNumberGenerator.GetBytes(8)) + "!a9");
        Success($"Created {form.Name.Trim()}.");
        return RedirectToAction(nameof(Index));
    }

    public IActionResult EditRoles(int id)
    {
        var user = Data.Users.Find(u => u.Id == id && !u.Roles.Contains("Customer"));
        if (user == null) return NotFound();
        ViewBag.Name = user.Name;
        return View(new EditRolesForm { Id = id, Roles = user.Roles });
    }

    [HttpPost]
    public IActionResult EditRoles(EditRolesForm form)
    {
        var data = Data;
        var user = data.Users.Find(u => u.Id == form.Id && !u.Roles.Contains("Customer"));
        if (user == null) return NotFound();
        ValidateRoles(form.Roles);
        if (!form.Roles.Contains("Administrator") && LastAdmin(data, user))
            ProblemWith("Keep at least one active administrator.");
        if (!ModelState.IsValid) { ViewBag.Name = user.Name; return View(form); }
        user.Roles = form.Roles.Distinct().ToArray();
        Save(data);
        Success($"Updated roles for {user.Name}.");
        return RedirectToAction(nameof(Index));
    }

    [HttpPost]
    public IActionResult ToggleStatus(int id)
    {
        var data = Data;
        var user = data.Users.Find(u => u.Id == id);
        if (user == null) return NotFound();
        if (LastAdmin(data, user)) return Conflict("Keep at least one active administrator.");
        user.Active = !user.Active;
        Save(data);
        Success($"Updated status for {user.Name}.");
        return RedirectToAction(nameof(Index));
    }

    [HttpPost]
    public IActionResult Unlock(int id)
    {
        var data = Data;
        var user = data.Users.Find(u => u.Id == id);
        if (user == null) return NotFound();
        user.LockoutEnd = null;
        Save(data);
        Success($"Unlocked {user.Name}.");
        return RedirectToAction(nameof(Index));
    }

    private void ValidateRoles(string[] roles)
    {
        if (roles.Length == 0 || roles.Except(UserRow.StaffRoles).Any())
            ProblemWith("Select one or more of the offered staff roles.");
    }

    private static bool LastAdmin(UsersSamples data, UserRow user) =>
        user.Active && user.Roles.Contains("Administrator")
        && data.Users.Count(u => u.Active && u.Roles.Contains("Administrator")) == 1;
}
