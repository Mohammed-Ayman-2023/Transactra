using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Users;

public sealed class EditRolesForm
{
    public int Id { get; set; }
    [MinLength(1, ErrorMessage = "Select at least one staff role.")] public string[] Roles { get; set; } = [];
}
