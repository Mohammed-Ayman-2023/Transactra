# Onboarding and account services

The Phase 1 screens use fictional records stored in the current browser session. Run `dotnet run --environment Development --project src/Transactra.Web` and use `/Dev` to switch personas. Switching roles in the same browser preserves sample changes. Database seeds run independently.

## Customer application

A new customer enters fictional identity and document metadata on the application form. Returned applicants correct their details on the same form. The status screen shows the reference, revision, decision reason and dated history. Persona 49 starts without an application, 43 has submitted and 45 has a returned application.
