# Transactra
Transactra is a simulated banking website supported by a relational database. It demonstrates how a database can protect financial records through atomic transfers, double-entry ledger entries, duplicate-request protection, controlled access, audit history, and rule-based fraud alerts
## Run the website

Install the .NET 8 SDK and SQL Server. Apply the scripts in [database setup](sql/README.md) in order for live onboarding and accounts. Set `ConnectionStrings__Transactra` to the connection string for your local database, then run:

```powershell
dotnet run --project src/Transactra.Web -- --environment Development
```

Open the URL printed by the app and visit `/Dev` to sign in as a seeded persona. Visit `/Examples` for the shared form pattern. The development persona picker is unavailable outside Development.
