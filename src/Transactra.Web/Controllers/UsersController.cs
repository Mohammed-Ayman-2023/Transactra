using System.Security.Cryptography;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Data;
using Transactra.Web.Infrastructure;
using Transactra.Web.Platform;
using Transactra.Web.Models.Users;

namespace Transactra.Web.Controllers;

[Authorize(Roles = Roles.Administrator)]
public sealed class UsersController(Db db, IPasswordHasher<object> passwordHasher, AccessRepository access, EmailSender mailer) : ScreenController
{
    private readonly UsersRepository repository = new(db);
    private int Actor => User.GetUserId();
    private string InviteKey => $"StaffInviteLink:{Actor}";

    public async Task<IActionResult> Index(UserFilter filter)
    {
        ViewBag.Filter = filter;
        ViewBag.InviteLink = HttpContext.Session.GetString(InviteKey);
        HttpContext.Session.Remove(InviteKey);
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

        // Nobody knows this password: the new staff member chooses their own through the invitation link.
        var hash = passwordHasher.HashPassword(new object(), Convert.ToBase64String(RandomNumberGenerator.GetBytes(32)));

        var result = await repository.CreateStaffAsync(Actor, email, form.Name.Trim(), form.Roles, hash);
        if (!result.Ok)
        {
            ModelState.AddModelError(string.Empty, ResultMessages.For(result.Code));
            return View(form);
        }

        var newUserId = Convert.ToInt32(result.Outputs["@NewUserId"]);
        var (tokenResult, token) = await access.CreateTokenAsync(Actor, newUserId, "Invite", 7 * 24 * 60);
        if (tokenResult.Ok)
        {
            var org = Transactra.Web.Platform.TenantContext.Require(HttpContext);
            var link = Url.Action("AcceptInvite", "Account", new { token }, Request.Scheme)!;
            await mailer.SendAsync(org.OrgId, email, $"You're invited to {org.Name} on Transactra",
                $"Hello {form.Name.Trim()},\n\n{User.GetDisplayName()} added you to {org.Name} on Transactra.\n" +
                $"Choose your password here (the link works once, for 7 days):\n\n{link}\n");
            HttpContext.Session.SetString(InviteKey, link);
        }
        TempData["Success"] = $"Created {form.Name.Trim()} and sent an invitation to {email}.";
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
