using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Compliance;

public record CaseNoteRow(DateTime When, string By, string Type, string Text);
