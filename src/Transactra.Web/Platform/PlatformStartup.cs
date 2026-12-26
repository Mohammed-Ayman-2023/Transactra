using Microsoft.AspNetCore.Identity;
using Microsoft.Extensions.Options;
using MySqlConnector;

namespace Transactra.Web.Platform;

/// <summary>
/// Runs before the app accepts requests: waits for MySQL, builds or upgrades the platform database, creates the first
/// platform administrator, upgrades every organization and (optionally) creates the public demo organization.
/// </summary>
public sealed class PlatformStartup(IServiceProvider services, IOptions<PlatformOptions> options, ILogger<PlatformStartup> logger) : IHostedService
{
    public async Task StartAsync(CancellationToken cancellationToken)
    {
        using var scope = services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<PlatformDb>();
        var migrator = scope.ServiceProvider.GetRequiredService<Migrator>();
        var organizations = scope.ServiceProvider.GetRequiredService<OrganizationStore>();
        var hasher = scope.ServiceProvider.GetRequiredService<IPasswordHasher<object>>();

        for (var attempt = 1; ; attempt++)
        {
            try { await using var probe = await db.OpenAdminAsync(); break; }
            catch (MySqlException ex) when (attempt < 30 && !cancellationToken.IsCancellationRequested)
            {
                logger.LogWarning("Waiting for MySQL ({Attempt}/30): {Message}", attempt, ex.Message);
                await Task.Delay(TimeSpan.FromSeconds(2), cancellationToken);
            }
        }

        await migrator.EnsurePlatformAsync();
        await migrator.EnsureBootstrapAdminAsync();
        await migrator.MigrateAllAsync();

        var settings = options.Value;
        if (settings.SeedDemoOrganization && Slugs.IsValid(settings.PublicDemoOrganization)
            && await organizations.FindBySlugAsync(settings.PublicDemoOrganization) is null)
        {
            logger.LogInformation("Creating the public demo organization '{Slug}'", settings.PublicDemoOrganization);
            var org = await organizations.CreateAsync(settings.PublicDemoOrganization, "Demo Bank", "EGP", "#34E39A", "demo-owner@transactra.local");
            var unusable = hasher.HashPassword(new object(), Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(32)));
            await migrator.ProvisionAsync(org, "demo-owner@transactra.local", "Demo owner", unusable, trainingData: true);
        }
    }

    public Task StopAsync(CancellationToken cancellationToken) => Task.CompletedTask;
}
