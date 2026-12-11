using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Accounts;
public record CustomerSearchRow(int Id,string Name,string Email,string Phone,string City,string Status,string? Risk,int? Tier);
