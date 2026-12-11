# Test record

Status: NOTHING IN THIS PROJECT HAS BEEN COMPILED OR RUN.

| Item | Result |
|---|---|
| Oracle 8i install of DDL, seed and packages | Not run. No Oracle database is available. |
| Forms 6i generation (f60gen) | Not run. No Forms Builder; specs are text, not .fmb. |
| Forms 6i runtime (f60run) | Not run. |

Static checks done on 2026-12-11 (reading, plus small scripts in the build sandbox):

1. Call signatures. Every `pm_*.name(...)` call in the form triggers, library, packages, SQL
   and menu was matched to a declaration in `plsql/*.pks` or PM_LIB by name and argument count.
   There were 5 flags, all false positives: a type reference (`pm_reports.t_lines`) and words
   in comments.
2. Columns. Every base-table item in `forms/*.txt` was compared with the CREATE/ALTER TABLE
   columns. The only flag was SAMPLE_PREMIUM, a non-base display item, which is expected.
3. Items. Every `:BLOCK.ITEM` used in the trigger files was compared with the spec. The missing
   CONTROL blocks in PM_BILLING and PM_CLAIM were added.
4. 8i syntax. There is no CASE, no DECODE in PL/SQL assignments, and no stored-package
   constants read from Forms.
5. Seed volume (INSERT counts): 120 customers, 180 policies, 180 properties, 150 claims,
   384 invoices, 317 payments, 142 inspections, 10 users.
6. Size: 8,803 nonblank, non-comment lines across SQL, PL/SQL, form specs and scripts.
7. Name clashes. Tables and packages share one namespace in Oracle. Four clashes were found
   (PM_CUSTOMERS, PM_POLICIES, PM_CLAIMS, PM_INSPECTIONS) and the packages were renamed `_pkg`.
   The clash check now reports none.
8. Unset globals. All GLOBAL reads in form triggers go through PM_NAV.get_global, which calls
   DEFAULT_VALUE first, so FRM-40815 cannot be raised by a missing global.
9. Scalar subqueries in static SQL (not accepted in 8i PL/SQL) were rewritten as grouped
   inline views in pm_reports, pm_inspections_pkg and 03_reference_backfill.sql.
10. Missing objects. Two LOV record groups queried tables that do not exist (pm_pay_methods,
   pm_claim_statuses); they now use fixed lists matching the CHECK constraints.
11. Direct DML. PM_POLICY and PM_INSPECTION no longer update their tables with default DML;
   inspections call record_result / reschedule, policies refuse in-place edits.
12. Logon. run_pm.bat no longer connects as PM_OWNER, and PM_MAIN no longer calls NEW_FORM
   from PRE-FORM when there is no login.

Checks 1 to 3 were re-run after these changes with the same results as above.

To be done by whoever installs this: run `install.sql` and capture USER_ERRORS, build the
.fmb files, run `compile_forms.bat` and capture the f60gen errors, then log in as each role
and walk through each form.
