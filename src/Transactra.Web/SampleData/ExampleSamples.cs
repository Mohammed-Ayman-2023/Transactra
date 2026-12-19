using Transactra.Web.Models.Examples;

namespace Transactra.Web.SampleData;

public static class ExampleSamples
{
    public static IReadOnlyList<ExampleRow> Rows { get; } = [new("Fictional item", 2)];
}
