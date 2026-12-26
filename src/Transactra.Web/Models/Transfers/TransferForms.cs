using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Transfers;

public sealed class LoginForm
{
    [Required, EmailAddress, StringLength(256)] public string Email { get; set; } = "";
    [Required, DataType(DataType.Password)] public string Password { get; set; } = "";
    public string? ReturnUrl { get; set; }
}

public sealed class RegisterForm
{
    [Required, StringLength(100, MinimumLength = 2), Display(Name = "Full name")] public string DisplayName { get; set; } = "";
    [Required, EmailAddress, StringLength(256)] public string Email { get; set; } = "";
    [Required, DataType(DataType.Password), StringLength(100, MinimumLength = 8),
     RegularExpression(@"^(?=.*[A-Z])(?=.*[a-z])(?=.*\d).+$", ErrorMessage = "Use at least one upper-case letter, one lower-case letter and one digit.")]
    public string Password { get; set; } = "";
    [Required, DataType(DataType.Password), Compare(nameof(Password)), Display(Name = "Confirm password")] public string ConfirmPassword { get; set; } = "";
}

public sealed class ChangePasswordForm
{
    [Required, DataType(DataType.Password), Display(Name = "Current password")] public string Current { get; set; } = "";
    [Required, DataType(DataType.Password), StringLength(100, MinimumLength = 8),
     RegularExpression(@"^(?=.*[A-Z])(?=.*[a-z])(?=.*\d).+$", ErrorMessage = "Use at least one upper-case letter, one lower-case letter and one digit."),
     Display(Name = "New password")] public string New { get; set; } = "";
    [Required, DataType(DataType.Password), Compare(nameof(New)), Display(Name = "Confirm new password")] public string Confirm { get; set; } = "";
}

public sealed class SendMoneyForm
{
    [Required, Display(Name = "From account")] public int? FromAccountId { get; set; }
    [Required, RegularExpression(@"^\d{12}$", ErrorMessage = "Enter the 12-digit account number."), Display(Name = "Recipient account number")]
    public string ToAccountNumber { get; set; } = "";
    [Required, Range(0.01, 1000000), Display(Name = "Amount")] public decimal? Amount { get; set; }
    [StringLength(140)] public string? Description { get; set; }
    public Guid IdempotencyKey { get; set; } = Guid.NewGuid();
    public string? RecipientName { get; set; }
}

public sealed class ReverseForm
{
    [Required] public string ReferenceNo { get; set; } = "";
    [Required, StringLength(140, MinimumLength = 10)] public string Reason { get; set; } = "";
}

public sealed class ForgotPasswordForm
{
    [Required, EmailAddress, StringLength(256), Display(Name = "Email")] public string Email { get; set; } = "";
}

public sealed class SetPasswordForm
{
    [Required] public string Token { get; set; } = "";
    [Required] public string Purpose { get; set; } = "";
    [Required, DataType(DataType.Password), StringLength(100, MinimumLength = 8),
     RegularExpression(@"^(?=.*[A-Z])(?=.*[a-z])(?=.*\d).+$", ErrorMessage = "Use at least one upper-case letter, one lower-case letter and one digit."),
     Display(Name = "New password")] public string New { get; set; } = "";
    [Required, DataType(DataType.Password), Compare(nameof(New)), Display(Name = "Confirm new password")] public string Confirm { get; set; } = "";
}
