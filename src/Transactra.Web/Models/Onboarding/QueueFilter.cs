using System.ComponentModel.DataAnnotations;
namespace Transactra.Web.Models.Onboarding;
public record QueueFilter(string? Status,DateOnly? From,DateOnly? To,bool Mine=false);
