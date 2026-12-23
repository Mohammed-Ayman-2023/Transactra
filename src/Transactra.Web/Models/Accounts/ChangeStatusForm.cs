using System.ComponentModel.DataAnnotations;
using Transactra.Web.Infrastructure;
namespace Transactra.Web.Models.Accounts;
public class ChangeStatusForm
{
    [Required] public string Number {get;set;}="";
    [Required,RegularExpression("Freeze|Unfreeze|Close")] public string ActionName {get;set;}="Freeze";
    [Required,StringLength(500,MinimumLength=10)] public string Reason {get;set;}="";
}
