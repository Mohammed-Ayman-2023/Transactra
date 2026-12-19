using Microsoft.AspNetCore.Mvc;
using Transactra.Web.Infrastructure;

namespace Transactra.Web.Controllers;
public class DevController(IWebHostEnvironment environment) : Controller
{
    public static readonly Dictionary<int,(string Name,string Role)> Personas = new()
    {
        [1]=("First administrator","Administrator"), [2]=("Operations officer","OperationsOfficer"),
        [5]=("Compliance analyst","ComplianceAnalyst"), [7]=("Second administrator","Administrator"),
        [9]=("Mona Hassan Shaker","Customer"), [43]=("Submitted applicant","Customer"),
        [45]=("Returned applicant","Customer"), [49]=("New applicant","Customer")
    };
    public IActionResult Index() => environment.IsDevelopment() ? View() : NotFound();
    [HttpPost] public async Task<IActionResult> Select(int id)
    {
        if (!environment.IsDevelopment() || !Personas.TryGetValue(id,out var person)) return NotFound();
        string[] roles = id == 7 ? [Roles.Administrator, Roles.ComplianceAnalyst] : [person.Role];
        await SignInHelper.SignInAsync(HttpContext, id, person.Name, id == 1 ? "admin@transactra.local" : $"persona{id}@transactra.local", roles);
        return LocalRedirect(person.Role switch { Roles.Administrator => "/Reports/Dashboard", Roles.ComplianceAnalyst => "/Alerts", Roles.OperationsOfficer => "/Onboarding/Queue", Roles.Customer when id == 9 => "/MyAccounts", _ => "/Application" });
    }
}
