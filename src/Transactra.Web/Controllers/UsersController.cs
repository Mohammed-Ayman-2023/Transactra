using System.Security.Cryptography;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Users;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class UsersController(Db db, IPasswordHasher<object> passwordHasher) : ScreenController
{
    private readonly UsersRepository repository = new(db);
    private int Actor => User.GetUserId();
    private string PasswordKey => $"StaffTempPassword:{Actor}";

    public async Task<IActionResult> Index(UserFilter filter)
    {
        ViewBag.Filter = filter;
        ViewBag.TemporaryPassword = HttpContext.Session.GetString(PasswordKey);
        HttpContext.Session.Remove(PasswordKey);
        return View(await repository.ListAsync(filter));
    }

    public IActionResult Create() => View(new CreateStaffForm());

    [HttpPost]
    public async Task<IActionResult> Create(CreateStaffForm form)
    {
        var email = form.Email?.Trim().ToLowerInvariant() ?? "";
        if (form.Roles.Length == 0 || form.Roles.Except(UserRow.StaffRoles).Any())
            ModelState.AddModelError(string.Empty, "Select one or more of the offered staff roles.");
        if (!ModelState.IsValid) return View(form);

        var tempPassword = Convert.ToHexString(RandomNumberGenerator.GetBytes(8)) + "!a9";
        var hash = passwordHasher.HashPassword(new object(), tempPassword);

        var result = await repository.CreateStaffAsync(Actor, email, form.Name.Trim(), form.Roles, hash);
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return View(form);
        }

        HttpContext.Session.SetString(PasswordKey, tempPassword);
        TempData["Success"] = $"Created {form.Name.Trim()}.";
        return RedirectToAction(nameof(Index));
    }

    public async Task<IActionResult> EditRoles(int id)
    {
        var user = await repository.GetByIdAsync(id);
        if (user == null || user.Roles.Contains(Roles.Customer)) return NotFound();
        ViewBag.Name = user.Name;
        return View(new EditRolesForm { Id = id, Roles = user.Roles });
    }

    [HttpPost]
    public async Task<IActionResult> EditRoles(EditRolesForm form)
    {
        var user = await repository.GetByIdAsync(form.Id);
        if (user == null || user.Roles.Contains(Roles.Customer)) return NotFound();
        if (form.Roles.Length == 0 || form.Roles.Except(UserRow.StaffRoles).Any())
            ModelState.AddModelError(string.Empty, "Select one or more of the offered staff roles.");
        if (!ModelState.IsValid) { ViewBag.Name = user.Name; return View(form); }

        var result = await repository.SetRolesAsync(Actor, form.Id, form.Roles);
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            ViewBag.Name = user.Name;
            return View(form);
        }

        TempData["Success"] = $"Updated roles for {user.Name}.";
        return RedirectToAction(nameof(Index));
    }

    [HttpPost]
    public async Task<IActionResult> ToggleStatus(int id)
    {
        var user = await repository.GetByIdAsync(id);
        if (user == null) return NotFound();

        var result = await repository.SetStatusAsync(Actor, id, activate: !user.Active);
        if (!result.Ok)
            TempData["Error"] = ResultMessages.For(result.Code);
        else
            TempData["Success"] = $"Updated status for {user.Name}.";
        return RedirectToAction(nameof(Index));
    }

    [HttpPost]
    public async Task<IActionResult> Unlock(int id)
    {
        var user = await repository.GetByIdAsync(id);
        if (user == null) return NotFound();

        var result = await repository.UnlockAsync(Actor, id);
        if (!result.Ok)
            TempData["Error"] = ResultMessages.For(result.Code);
        else
            TempData["Success"] = $"Unlocked {user.Name}.";
        return RedirectToAction(nameof(Index));
    }
}
