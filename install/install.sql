REM ============================================================
REM install.sql - Property Management (Oracle Forms 6i client-server)
REM Run from SQL*Plus as the schema owner PM_OWNER, never as SYS or SYSTEM.
REM   sqlplus PM_OWNER@PMDEV @install\install.sql
REM NOT compiled or executed in this sandbox (no Oracle 8i instance available).
REM ============================================================
SET ECHO ON
SET DEFINE OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

@@..\sql\oracle\00_reset.sql
@@..\sql\oracle\01_schema.sql
@@..\sql\oracle\01a_lookups.sql
@@..\sql\oracle\01b_reference_ddl.sql
@@..\plsql\pm_security.pks
@@..\plsql\pm_security.pkb
@@..\plsql\pm_validation.pks
@@..\plsql\pm_validation.pkb
@@..\plsql\pm_csv.pks
@@..\plsql\pm_csv.pkb
@@..\plsql\pm_customers_pkg.pks
@@..\plsql\pm_customers_pkg.pkb
@@..\plsql\pm_underwriting.pks
@@..\plsql\pm_underwriting.pkb
@@..\plsql\pm_policies_pkg.pks
@@..\plsql\pm_policies_pkg.pkb
@@..\plsql\pm_claims_pkg.pks
@@..\plsql\pm_claims_pkg.pkb
@@..\plsql\pm_billing.pks
@@..\plsql\pm_billing.pkb
@@..\plsql\pm_inspections_pkg.pks
@@..\plsql\pm_inspections_pkg.pkb
@@..\plsql\pm_reports.pks
@@..\plsql\pm_reports.pkb
@@..\plsql\pm_batch.pks
@@..\plsql\pm_batch.pkb
@@..\plsql\pm_dashboard.pks
@@..\plsql\pm_dashboard.pkb
@@..\plsql\pm_audit.pks
@@..\plsql\pm_audit.pkb
@@..\plsql\triggers.sql
@@..\sql\oracle\02_seed.sql
@@..\sql\oracle\03_reference_backfill.sql
COMMIT;
PROMPT Install script finished. Check USER_ERRORS for any package that did not compile.
