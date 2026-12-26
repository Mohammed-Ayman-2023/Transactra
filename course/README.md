# Course edition (CSAI 202, Fall 2026)

Transactra started as the team project for **CSAI 202 · Introduction to Database Systems** at Zewail City of Science and Technology. Everything delivered for the course is kept here, unchanged, for reference. The final course release is tag [`v1.0.0`](https://github.com/Mohammed-Ayman-2023/Transactra/releases/tag/v1.0.0) (verification update v1.0.1).

| Folder | Contents |
|---|---|
| `docs/` | SRS (`01_SRS.pdf`), ERD and schema report (`02_ERDs_and_Schema.pdf`), traceability matrix, module reports, final report, team notes |
| `sqlserver/` | The SQL Server reference design: schema, procedures, views, seeds, the 78-query catalogue and `build_database.sql` |
| `deliverables/` | Phase 1 package (create-and-seed script, queries, `Transactra.bak`) and the Phase 2 final report |
| `tests/` | SQL Server test suites, manual / NFR / usability checklists, performance evidence |
| `tools/` | Seed generator and report builder used for the course |

The paths inside these documents refer to the repository layout at `v1.0.1`, before this folder existed. For example, `sql/schema/` is now `course/sqlserver/schema/` and `deliverables/` is now `course/deliverables/`.

The hosted platform (version 2 and later) runs on the MySQL edition in `/sql/mysql`. That edition keeps the same 24-table banking model and guarantees, and adds one database per organization.

**Team:**
- Mohammed Ayman Elboghdadi (team lead; access, transfers and ledger)
- Youssef Mohamed Mahmoud (database foundation; onboarding and accounts)
- Ammar Khaled Mostafa (users, compliance, reporting and oversight)
