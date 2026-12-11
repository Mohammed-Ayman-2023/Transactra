using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Mvc;
using System.Security.Claims;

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
        var claims = new List<Claim> {new(ClaimTypes.NameIdentifier,id.ToString()),new(ClaimTypes.Name,person.Name),new(ClaimTypes.Role,person.Role)};
        if(id==7) claims.Add(new(ClaimTypes.Role,"ComplianceAnalyst"));
        await HttpContext.SignInAsync(new ClaimsPrincipal(new ClaimsIdentity(claims,CookieAuthenticationDefaults.AuthenticationScheme)));
        return LocalRedirect(person.Role switch {"Administrator"=>"/Tiers","OperationsOfficer"=>"/Onboarding/Queue","Customer" when id==9=>"/MyAccounts","Customer"=>"/Application",_=>"/"});
    }
}
