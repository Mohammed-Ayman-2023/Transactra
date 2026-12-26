using System.Net;
using System.Net.Mail;
using Microsoft.Extensions.Options;
using MySqlConnector;

namespace Transactra.Web.Platform;

/// <summary>
/// Sends platform email (invitations, password resets, welcome messages) through SMTP when Smtp:Host is configured.
/// Every message is also written to the platform email log, so operators can see what was sent; without SMTP the log
/// is the outbox (useful in development and self-hosted trials).
/// </summary>
public sealed class EmailSender(IOptions<SmtpOptions> options, PlatformDb db, ILogger<EmailSender> logger)
{
    private readonly SmtpOptions smtp = options.Value;
    public bool SmtpConfigured => !string.IsNullOrWhiteSpace(smtp.Host);

    public async Task SendAsync(int? orgId, string to, string subject, string body)
    {
        var status = "Logged";
        if (SmtpConfigured)
        {
            try
            {
                using var client = new SmtpClient(smtp.Host, smtp.Port) { EnableSsl = smtp.EnableSsl };
                if (!string.IsNullOrEmpty(smtp.UserName)) client.Credentials = new NetworkCredential(smtp.UserName, smtp.Password);
                using var message = new MailMessage { From = new MailAddress(ParseAddress(smtp.From).Address, ParseAddress(smtp.From).DisplayName), Subject = subject, Body = body };
                message.To.Add(to);
                await client.SendMailAsync(message);
                status = "Sent";
            }
            catch (Exception ex)
            {
                status = "Failed";
                logger.LogError(ex, "Sending email to {Recipient} failed", to);
            }
        }
        else logger.LogInformation("Email to {Recipient} logged (no SMTP configured): {Subject}", to, subject);

        try
        {
            await using var connection = await db.OpenPlatformAsync();
            await using var command = new MySqlCommand(
                "INSERT INTO email_log(orgId, recipient, subject, body, status) VALUES (@o, @r, @s, @b, @st)", connection);
            command.Parameters.AddWithValue("@o", (object?)orgId ?? DBNull.Value);
            command.Parameters.AddWithValue("@r", to);
            command.Parameters.AddWithValue("@s", subject);
            command.Parameters.AddWithValue("@b", body);
            command.Parameters.AddWithValue("@st", status);
            await command.ExecuteNonQueryAsync();
        }
        catch (Exception ex) { logger.LogWarning(ex, "Could not write the email log"); }
    }

    private static MailAddress ParseAddress(string value)
    {
        try { return new MailAddress(value); } catch (FormatException) { return new MailAddress("no-reply@transactra.app", "Transactra"); }
    }

    public async Task<List<EmailLogRow>> RecentAsync(int take = 50)
    {
        await using var connection = await db.OpenPlatformAsync();
        await using var command = new MySqlCommand(
            $"SELECT l.createdAt, o.slug, l.recipient, l.subject, l.body, l.status FROM email_log l LEFT JOIN organizations o ON o.orgId = l.orgId ORDER BY l.emailId DESC LIMIT {take}",
            connection);
        await using var reader = await command.ExecuteReaderAsync();
        var list = new List<EmailLogRow>();
        while (await reader.ReadAsync())
            list.Add(new(reader.GetDateTime(0), reader.IsDBNull(1) ? null : reader.GetString(1), reader.GetString(2), reader.GetString(3), reader.GetString(4), reader.GetString(5)));
        return list;
    }
}

public sealed record EmailLogRow(DateTime CreatedAt, string? OrgSlug, string Recipient, string Subject, string Body, string Status);
