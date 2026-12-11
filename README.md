# Source-property-management-Oracle Forms
## Property insurance, Oracle Forms 6i client-server (2000-2005 era)

Target: a Windows client-server application. Oracle Forms 6i Developer/Runtime runs on the
client PC and talks to an Oracle 8i (8.1.7) database over Net8 (SQL*Net, TCP 1521).
The module list follows the reference thick client `dotnetthickclient_code`
(VB.NET WinForms + SQL Server), re-expressed the way a 2000-2005 Oracle shop built it:
forms plus a PL/SQL library on the client, and business rules in stored packages.

## Status (read this first)

- Nothing here has been compiled or run. Oracle Forms 6i Builder, the Forms runtime and
  Oracle 8i are proprietary products. They were not available in the build environment, and
  they are not bundled here.
- `forms/*.txt` are reviewable text specifications, not binary `.fmb` modules. Building the
  `.fmb`, `.mmb` and `.pll` files needs Forms Builder 6i (see `forms/README.md`).
- The DDL and PL/SQL use Oracle 8i syntax (no CASE in PL/SQL, no scalar subqueries in static
  SQL, NEXTVAL via DUAL, top-N via dynamic SQL). None of it has been compiled.
- All checks so far were static (reading, plus scripts that cross-check call signatures and
  item/column names). See `docs/test-record.md`.

## Forms

| Form | Purpose | Main packages |
|---|---|---|
| PM_LOGIN | Sign-on check, role lookup | pm_security |
| PM_MAIN | Dashboard: counts, renewals due, my tasks | pm_dashboard |
| PM_CUST_SEARCH | Customer search grid | pm_customers_pkg.search |
| PM_CUSTOMER | Customer maintenance, risk tier, deactivate/reactivate | pm_customers_pkg |
| PM_POLICY | Quote, activate, cancel, referral status | pm_policies_pkg, pm_underwriting |
| PM_CLAIM | FNOL, status workflow, payments with approval | pm_claims_pkg |
| PM_REFERRAL | Underwriting referral queue and decisions | pm_underwriting |
| PM_MORATORIUM | Moratoriums by state/product, rate table | pm_underwriting, pm_policies_pkg |
| PM_BILLING | Invoices, payments, overdue and expiry jobs | pm_billing, pm_batch |
| PM_INSPECTION | Property inspections | pm_inspections_pkg |
| PM_REPORTS | Claims register CSV, nightly batch | pm_reports, pm_batch |
| PM_AUDIT | Audit log viewer (500 rows, 92 days max) | pm_audit |

The menu is `forms/menus/PM_MENU.txt`, and the shared library is `forms/lib/PM_LIB.pll.sql`.

## Layout

- `sql/oracle/`: reset, schema, lookups, reference DDL, seed data (salted hashes only), backfill.
- `plsql/`: package specs (`.pks`) and bodies (`.pkb`), plus `triggers.sql`.
- `forms/`: form specs, `triggers/` trigger text, `lib/` library, `menus/` menu.
- `reports/`: a report layout sample.
- `install/`: `install.sql` (SQL*Plus), `create_app_users.sql` (role, grants, synonyms; no
  passwords), `compile_forms.bat` (f60gen), `run_pm.bat` (f60run).
- `config/tnsnames.ora.template`: connection template with no credentials.
- `docs/`: architecture, reference mapping, network matrix, deployment profiles,
  dependency inventory, research sources and test record, plus two HTML reports:
  `docs/project-summary.html` and `docs/tech-stack-report.html`.

## Install outline (once you have licensed Oracle software)

1. Install Oracle 8i (8.1.7) and create the schema owner PM_OWNER. Do not use SYS or SYSTEM.
   Create one Oracle account per application user, matching `PM_USERS.username`.
2. Copy `config/tnsnames.ora.template` to the client's `tnsnames.ora`, then fill in the host and service.
3. Run `sqlplus PM_OWNER@PMDEV @install\install.sql`, then check `SELECT * FROM USER_ERRORS`.
   The order is reset, schema, lookups, reference DDL, then packages: security, validation,
   csv, customers, underwriting, policies, claims, billing, inspections, reports, batch,
   dashboard, audit. After that come triggers, seed and backfill.
4. As a DBA, run `sqlplus system@PMDEV @install\create_app_users.sql`. It creates PM_APP_ROLE
   (SELECT on tables and views except PM_USERS, EXECUTE on the packages, no direct DML) and
   public synonyms. Create the Oracle account for each seeded user with your site process and
   `GRANT CREATE SESSION, PM_APP_ROLE` to it.
5. In Forms Builder 6i, build the `.pll`, `.mmb` and `.fmb` files from the specs, then
   `set PM_USERID=...` in the session and run `install\compile_forms.bat`.
6. Start the client with `install\run_pm.bat`. It passes no userid, so PM_LOGIN signs the
   session on with the user's own Oracle account (never PM_OWNER).

Initial passwords are not stored anywhere in this project. Set them with your site's
administrator process. If you install this, please send back the USER_ERRORS output and
any f60gen errors so the source can be corrected.

Package naming: the packages for customers, policies, claims and inspections end in `_pkg`
(for example `pm_claims_pkg`) because an Oracle schema cannot hold a table and a package with
the same name (ORA-00955).
