using System.Text;

namespace Transactra.Web.Platform;

/// <summary>
/// Splits a mysql-client script into statements the way the mysql command-line client does:
/// honours <c>DELIMITER</c> lines and ignores delimiters inside quotes, backticks and comments.
/// The migration scripts are run statement by statement through MySqlConnector, which has no client-side DELIMITER support.
/// </summary>
public static class SqlScript
{
    public static IReadOnlyList<string> Split(string script)
    {
        var statements = new List<string>();
        var current = new StringBuilder();
        var delimiter = ";";
        var i = 0;
        var atLineStart = true;
        while (i < script.Length)
        {
            if (atLineStart)
            {
                // A DELIMITER directive is a whole line, outside any statement text on that line.
                var lineEnd = script.IndexOf('\n', i);
                var line = (lineEnd < 0 ? script[i..] : script[i..lineEnd]).Trim();
                if (line.StartsWith("DELIMITER ", StringComparison.OrdinalIgnoreCase) && current.ToString().Trim().Length == 0)
                {
                    delimiter = line["DELIMITER ".Length..].Trim();
                    i = lineEnd < 0 ? script.Length : lineEnd + 1;
                    continue;
                }
            }
            var c = script[i];
            atLineStart = false;

            if (c == '\n') { current.Append(c); i++; atLineStart = true; continue; }

            // Comments: "-- " to end of line, "#" to end of line, "/* ... */" (kept out of the statement).
            if (c == '-' && i + 2 < script.Length && script[i + 1] == '-' && char.IsWhiteSpace(script[i + 2]) || c == '#')
            {
                var end = script.IndexOf('\n', i);
                i = end < 0 ? script.Length : end;
                continue;
            }
            if (c == '/' && i + 1 < script.Length && script[i + 1] == '*')
            {
                var end = script.IndexOf("*/", i + 2, StringComparison.Ordinal);
                i = end < 0 ? script.Length : end + 2;
                current.Append(' ');
                continue;
            }

            // Quoted text: '...', "...", `...` with doubled-quote and backslash escapes.
            if (c is '\'' or '"' or '`')
            {
                var start = i++;
                while (i < script.Length)
                {
                    if (script[i] == '\\' && c != '`') { i += 2; continue; }
                    if (script[i] == c)
                    {
                        if (i + 1 < script.Length && script[i + 1] == c) { i += 2; continue; }
                        i++;
                        break;
                    }
                    i++;
                }
                current.Append(script, start, Math.Min(i, script.Length) - start);
                continue;
            }

            if (string.CompareOrdinal(script, i, delimiter, 0, delimiter.Length) == 0)
            {
                Flush(current, statements);
                i += delimiter.Length;
                continue;
            }
            current.Append(c);
            i++;
        }
        Flush(current, statements);
        return statements;
    }

    private static void Flush(StringBuilder current, List<string> statements)
    {
        var text = current.ToString().Trim();
        if (text.Length > 0) statements.Add(text);
        current.Clear();
    }
}
