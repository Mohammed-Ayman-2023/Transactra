namespace Transactra.Web.Models.Users;

public sealed class UserRow
{
    public int Id { get; init; }
    public string Name { get; init; } = "";
    public string Email { get; init; } = "";
    public string[] Roles { get; set; } = [];
    public bool Active { get; set; } = true;
    public DateTime? LockoutEnd { get; set; }
    public bool Locked => LockoutEnd > Infrastructure.Display.Now;
    public bool MustChangePassword { get; init; }

    public static readonly string[] StaffRoles = ["OperationsOfficer", "ComplianceAnalyst", "Administrator"];
}
