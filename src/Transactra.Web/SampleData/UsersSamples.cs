using Transactra.Web.Infrastructure;
using Transactra.Web.Models.Users;

namespace Transactra.Web.SampleData;

public sealed class UsersSamples
{
    public List<UserRow> Users { get; set; } = [];
    public static UsersSamples Create() => new()
    {
        Users =
        [
            new() { Id = 1, Name = "Nadia Samir", Email = "admin@transactra.local", Roles = ["Administrator"], MustChangePassword = true },
            new() { Id = 2, Name = "Omar Fathy", Email = "omar.fathy@transactra.local", Roles = ["OperationsOfficer"] },
            new() { Id = 3, Name = "Nada Shaker", Email = "nada.shaker@transactra.local", Roles = ["OperationsOfficer"] },
            new() { Id = 4, Name = "Hassan Adel", Email = "hassan.adel@transactra.local", Roles = ["OperationsOfficer"], LockoutEnd = Display.Now.AddMinutes(10) },
            new() { Id = 5, Name = "Aya Nabil", Email = "aya.nabil@transactra.local", Roles = ["ComplianceAnalyst"] },
            new() { Id = 6, Name = "Kareem Anwar", Email = "kareem.anwar@transactra.local", Roles = ["ComplianceAnalyst"] },
            new() { Id = 7, Name = "Laila Mostafa", Email = "laila.mostafa@transactra.local", Roles = ["Administrator", "ComplianceAnalyst"] },
            new() { Id = 8, Name = "Tarek Zaki", Email = "tarek.zaki@transactra.local", Roles = ["OperationsOfficer"], Active = false },
            new() { Id = 9, Name = "Mona Hassan Shaker", Email = "mona@transactra.local", Roles = ["Customer"] },
            new() { Id = 10, Name = "Omar Nabil Farid", Email = "omar.nabil@transactra.local", Roles = ["Customer"] },
            new() { Id = 11, Name = "Salma Adel Zaki", Email = "salma@transactra.local", Roles = ["Customer"] }
        ]
    };
}
