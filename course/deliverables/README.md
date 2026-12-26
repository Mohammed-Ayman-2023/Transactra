# Submission package

| File | Contents | Status |
|---|---|---|
| `phase1/Transactra_Create_and_Seed.sql` | Whole SQL Server database + sample data in one script (same as `build_database.sql`) | Ready |
| `phase1/Transactra_Queries.sql` | All 78 application queries | Ready |
| `phase1/Transactra.bak` | SQL Server backup of a fresh build with all sample data (verified by test restore) | Ready |
| `../build_database_mysql.sql` | One-shot MySQL 8 build + sample data (the database the website runs on) | Ready |
| `phase2/Transactra_Final_Report.docx` | Final report: Analysis, Design, Implementation, Testing, Workload (source: `docs/report/FINAL_REPORT.md`, built with `tools/report/md2docx.js`) | Ready |
| `phase2/Transactra_Demo.mp4` | ≤ 5 min demo video (`docs/report/demo_video_script.md`) | **Record and add** |

Rebuild the report after editing the markdown: `node tools/report/md2docx.js docs/report/FINAL_REPORT.md deliverables/phase2/Transactra_Final_Report.docx` (needs the `docx` npm package), then open it in Word and update the table of contents.
