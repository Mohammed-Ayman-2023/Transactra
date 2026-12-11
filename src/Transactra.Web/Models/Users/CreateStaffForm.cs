using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Users;

public sealed class CreateStaffForm
{
    [Required, StringLength(100, MinimumLength = 2)] public string Name { get; set; } = "";
    [Required, StringLength(256), EmailAddress] public string Email { get; set; } = "";
    [MinLength(1, ErrorMessage = "Select at least one staff role.")] public string[] Roles { get; set; } = [];
}
