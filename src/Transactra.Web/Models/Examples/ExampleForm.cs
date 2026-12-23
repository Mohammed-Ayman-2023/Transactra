using System.ComponentModel.DataAnnotations;

namespace Transactra.Web.Models.Examples;

public sealed class ExampleForm
{
    [Required] public string Label { get; set; } = "";
    [Range(1, 10)] public int Quantity { get; set; } = 1;
}

public record ExampleRow(string Label, int Quantity);
