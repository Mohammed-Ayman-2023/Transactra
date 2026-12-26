using Microsoft.Extensions.Options;
using MySqlConnector;

namespace Transactra.Web.Platform;

/// <summary>
/// Rebuilds the public demo organization on a schedule (Platform:DemoResetHours, default 24; 0 turns it off), so whatever
/// visitors change there is gone by the next day. Its owner account is kept; everything else returns to the training dataset.
/// </summary>
public sealed class DemoResetService(IServiceProvider services, IOptions<PlatformOptions> options, IConfiguration configuration,
    ILogger<DemoResetService> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        var hours = configuration.GetValue("Platform:DemoResetHours", 24.0);
        var slug = options.Value.PublicDemoOrganization;
        if (hours <= 0 || string.IsNullOrWhiteSpace(slug)) return;
        using var timer = new PeriodicTimer(TimeSpan.FromHours(hours));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                using var scope = services.CreateScope();
                var organizations = scope.ServiceProvider.GetRequiredService<OrganizationStore>();
                var migrator = scope.ServiceProvider.GetRequiredService<Migrator>();
                var db = scope.ServiceProvider.GetRequiredService<PlatformDb>();
                var org = await organizations.FindBySlugAsync(slug);
                if (org is null || !org.IsActive) continue;
                await using var connection = await db.OpenAdminAsync(org.DbName);
                await using var find = new MySqlCommand(
                    "SELECT u.userId FROM users u JOIN user_roles ur ON ur.userId = u.userId AND ur.roleId = 4 WHERE u.email = @e LIMIT 1", connection);
                find.Parameters.AddWithValue("@e", org.OwnerEmail);
                if (await find.ExecuteScalarAsync() is not int ownerId) { logger.LogWarning("Demo owner {Email} not found; skipping reset", org.OwnerEmail); continue; }
                await migrator.ResetAsync(org, ownerId, trainingData: true, actor: "scheduled demo reset");
                logger.LogInformation("Public demo organization {Slug} was reset", slug);
            }
            catch (Exception ex) { logger.LogError(ex, "Resetting the public demo organization failed"); }
        }
    }
}
