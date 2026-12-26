using System.Globalization;
using Transactra.Web.Platform;

namespace Transactra.Web.Infrastructure;

/// <summary>Turns an organization's brand colour into the CSS variables the design system reads.</summary>
public static class Branding
{
    public static string CssVariables(Organization? org)
    {
        if (org is null || !TryParse(org.AccentColor, out var r, out var g, out var b)) return "";
        static string Hex(int r, int g, int b) => $"#{r:X2}{g:X2}{b:X2}";
        var (r6, g6, b6) = ((int)(r * .82), (int)(g * .82), (int)(b * .82));
        var (rl, gl, bl) = (r + (255 - r) / 2, g + (255 - g) / 2, b + (255 - b) / 2);
        return string.Create(CultureInfo.InvariantCulture,
            $"--tx-mint:{Hex(r, g, b)};--tx-mint-600:{Hex(r6, g6, b6)};--tx-mint-soft:rgba({r},{g},{b},.12);" +
            $"--bs-primary-rgb:{r},{g},{b};--bs-link-color-rgb:{r},{g},{b};--bs-link-hover-color:{Hex(rl, gl, bl)};--bs-link-hover-color-rgb:{rl},{gl},{bl};");
    }

    public static string Initials(string name) =>
        string.Concat(name.Split(' ', StringSplitOptions.RemoveEmptyEntries).Take(2).Select(w => char.ToUpperInvariant(w[0])));

    private static bool TryParse(string hex, out int r, out int g, out int b)
    {
        r = g = b = 0;
        if (hex.Length != 7 || hex[0] != '#') return false;
        return int.TryParse(hex.AsSpan(1, 2), NumberStyles.HexNumber, null, out r)
            && int.TryParse(hex.AsSpan(3, 2), NumberStyles.HexNumber, null, out g)
            && int.TryParse(hex.AsSpan(5, 2), NumberStyles.HexNumber, null, out b);
    }
}
