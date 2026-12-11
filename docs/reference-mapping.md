# Mapping from the reference app (dotnetthickclient_code)

The reference app is a VB.NET Windows Forms MDI client on SQL Server, with its logic in T-SQL
stored procedures. This project keeps the same split: thin screens and rules in the database.
The screens become Forms 6i modules, and the T-SQL becomes Oracle 8i PL/SQL packages.

| Reference screen / area | Forms module | Package |
|---|---|---|
| Login | PM_LOGIN | pm_security |
| Main MDI + dashboard | PM_MENU + PM_MAIN | pm_dashboard |
| Customer search | PM_CUST_SEARCH | pm_customers_pkg.search |
| Customer detail | PM_CUSTOMER | pm_customers_pkg.save_customer / deactivate / reactivate |
| Policy / quote | PM_POLICY | pm_policies_pkg, pm_underwriting |
| Claims / FNOL / payments | PM_CLAIM | pm_claims_pkg |
| Underwriting referrals | PM_REFERRAL | pm_underwriting.queue / decide |
| Moratoriums, rate tables | PM_MORATORIUM | pm_underwriting, pm_policies_pkg.calc_premium |
| Billing | PM_BILLING | pm_billing |
| Inspections | PM_INSPECTION | pm_inspections_pkg |
| Reports / export | PM_REPORTS | pm_reports, pm_batch |
| Audit viewer | PM_AUDIT | pm_audit |

Rules ported from the reference app:

- The customer number is `CUS` plus 7 digits, and the customer type is I, C or T.
- Risk tier: a credit score of 750 or more is PREFERRED, 650 or more is STANDARD, and anything
  lower is SUBSTANDARD. A missing score gives STANDARD.
- Moratorium types are NEW_BUSINESS, RENEWAL and ALL.
- Referral statuses are PENDING, APPROVED, DECLINED and CONDITIONAL. Coverage above 250,000 is
  referred, and a policy with a pending referral cannot be activated.

Not carried over: commission statements, user management, system configuration and lookup
maintenance screens. The reference app's PowerShell/Task Scheduler jobs are reduced to
pm_batch.run_nightly.

**Security defect in the reference app (not copied here).** The reference `docker-compose.yml`
sets a hard-coded `MSSQL_SA_PASSWORD`, and `src/PropertyInsuranceClaims/App.config` connects
as `sa` with a hard-coded password. Rotate that password, stop using `sa` for the application,
and move the secret out of source control. This project stores no credentials:
`tnsnames.ora.template` has none, and `compile_forms.bat` takes `PM_USERID` from the environment.
