# Architecture

This is a two-tier client-server design, as typically built with Forms 6i on Oracle 8i.

    Windows PC                                         Database server
    +----------------------------------+   Net8 TCP   +----------------------------------+
    | f60run  PM_MENU.mmx              |    1521      | Oracle 8i (8.1.7), schema PM_OWNER |
    |   PM_*.fmx  (12 forms)           | -----------> |   17 PM_* tables, sequences        |
    |   PM_LIB.plx (client PL/SQL)     |              |   13 packages (rules + authz)      |
    +----------------------------------+              |   row triggers (audit columns)     |
                                                      +----------------------------------+

- **Rules in the database.** The packages are pm_security, pm_validation, pm_csv, pm_customers_pkg,
  pm_underwriting, pm_policies_pkg, pm_claims_pkg, pm_billing, pm_inspections_pkg, pm_reports, pm_batch,
  pm_dashboard and pm_audit. Forms triggers only collect input, call a package and show the result.
- **Authorisation at the database boundary.** Package entry points that read or change
  business data call `pm_security.require_perm`. pm_dashboard filters each tile and list with
  `has_perm` and the current user id instead. pm_validation and pm_csv are helpers with no data access. The menu and buttons also hide actions by role through PM_ROLE,
  but that is convenience only. `install/create_app_users.sql` gives the client role SELECT
  only, so a user connected with SQL*Plus cannot change rows except through the packages.
  PM_USERS is not granted at all; LOVs read the PM_USERS_V view, which has no salt or hash.
- **Form DML.** PM_CUSTOMER, PM_CLAIM, PM_POLICY and PM_INSPECTION replace default DML with
  ON-INSERT / ON-UPDATE / ON-DELETE triggers that call the packages or refuse the change.
- **Identity.** The Oracle session user (USER) must match an active PM_USERS row. That row
  supplies the role: ADMIN, ADJUSTER, UNDERWRITER or CLERK. PM_USERS also keeps a per-user
  salt, an iterated hash and lockout counters for sites that want an application password on
  top of the database login.
- **Audit.** Packages write PM_AUDIT_LOG rows, and PM_AUDIT reads them through pm_audit.search.
- **Batch.** pm_batch.run_nightly runs overdue marking and policy expiry. The era-typical way to
  schedule it is DBMS_JOB or an OS scheduler calling SQL*Plus. Neither is configured here.

The business rules ported from the reference app, and the screen mapping, are in
`docs/reference-mapping.md`.
