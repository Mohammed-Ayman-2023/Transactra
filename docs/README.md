# Transactra documents

| Document | Version and purpose |
|---|---|
| [Software requirements specification](01_SRS.pdf) | Original course SRS. The schema differences are recorded below. |
| [ERDs and schema](02_ERDs_and_Schema.pdf) | Revision 2. The table and relationship inventories match the SQL schema. |
| [Editable diagrams](diagrams/transactra.drawio) | Six diagram pages rebuilt from the SQL foreign keys. |
| [ER diagrams](diagrams/erd_identity_onboarding_accounts.png) | Crow's-foot ER diagrams generated from the built database ([identity, onboarding, accounts](diagrams/erd_identity_onboarding_accounts.png); [money, compliance, oversight](diagrams/erd_money_compliance_oversight.png)); Mermaid sources alongside. |
| [Architecture](diagrams/architecture.png) | Layer diagram used in the final report. |
| [Onboarding and accounts report](report/onboarding_accounts.md) | Query evidence, implementation, validation, demo and workload. |
| [Compliance and oversight report](report/compliance_oversight.md) | Ammar's implementation and verification evidence. |
| [Access and transfers report](report/access_transfers.md) | Mohammed's implementation and verification evidence. |
| [Non-functional evidence](report/nfr.md) | NFR-01 to NFR-11 summary (#41). |
| [Final report](report/FINAL_REPORT.md) | Analysis, design, implementation, testing, workload (#37). Word copy in `deliverables/phase2/`. |
| [Demo video script](report/demo_video_script.md) | Five-minute storyboard for the three recorded parts. |
| [Traceability](TRACEABILITY.md) | Every requirement → issue, SQL object, query, screen, test. |
| [Screenshots](images/) | Current UI (dark emerald design) used in the main README. Report evidence screenshots are in `report/screenshots/`. |
| [Initial ERD draft](archive/ERDs_Initial_Phase_1.1.pdf) | Phase 1.1 submission, kept for history. Superseded by Revision 2. |
| [Team notes](team/youssef_issues.md) | Issue-to-deliverable map for Youssef's work package. |

## Design changes since the SRS

Appendix A and the class model use logical entity names. SQL uses the following physical names.

| SRS entity | SQL table | Column or key differences |
|---|---|---|
| AppUser / User | users | Same named fields |
| Role | roles | Same named fields |
| UserRole | user_roles | `assignedById` → `assignedBy` |
| KycTier | kyc_tiers | Same named fields |
| Customer | customers | Same named fields |
| WatchlistEntry | watchlist_entries | Same named fields |
| KYCApplication | kyc_applications | `assignedOfficerId` → `reviewedBy`. `decidedById` → `decidedBy`. |
| KYCDocument | kyc_documents | Composite primary key `(applicationId, documentType)`. The surrogate `documentId` was removed. |
| ScreeningResult | screening_results | `runById` → `runBy`. `dispositionById` → `dispositionedBy`. |
| Account | accounts | The optional temporal fields `validFrom` and `validTo` were omitted. |
| CheckingAccount | checking_accounts | Includes `accountType` for the composite account reference |
| SavingsAccount | savings_accounts | Includes `accountType` for the composite account reference |
| WalletAccount | wallet_accounts | Includes `accountType` for the composite account reference |
| Transfer | transfers | `initiatedById` → `initiatedBy`. `reversalOfTransferId` → `reversalOfId`. |
| LedgerEntry | ledger_entries | Composite primary key `(transferId, entryType)`. `entryId` remains a unique posting sequence. |
| IdempotencyRecord | idempotency_records | `expiresAt` is computed from `createdAt`. |
| FraudRule | fraud_rules | SQL uses the rule codes in issue #4. |
| Alert | alerts | `closedById` → `closedBy` |
| AlertTransfer | alert_transfers | Same named fields |
| ComplianceCase | compliance_cases | `assignedToId` → `assignedTo`. `openedById` → `openedBy`. |
| CaseNote | case_notes | `authorId` → `writtenBy` |
| AuditLog | audit_logs | `actorUserId` → `performedBy` |
| ReconciliationRun | reconciliation_runs | `runById` → `runBy` |
| ReconciliationException | reconciliation_exceptions | Same named fields |

The initial ERD draft listed five separate entities that the physical schema represents through the account audit trail, direct alert account and case foreign keys, case notes, and the tier and fraud-rule tables. The current schema stays at 24 tables. The SQL query catalog uses UTC timestamps as required by issue #39.
