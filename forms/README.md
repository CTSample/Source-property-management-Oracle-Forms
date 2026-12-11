# forms/: Oracle Forms 6i source specifications

These files are readable source specifications, not a built Forms application.

- There are no `.fmb`, `.mmb` or `.pll` binaries, because Oracle Forms Builder was not available.
- Nothing here has been compiled, run, or checked against a Forms 6i runtime or an Oracle database.
  Built-in names (NAME_IN, DEFAULT_VALUE, ERASE, SET_ITEM_PROPERTY, CREATE_GROUP_FROM_QUERY,
  CALL_FORM, EXECUTE_QUERY and others) follow the Forms 6i documentation from memory. Treat
  property constants and signatures as unverified.

## Contents

| Path | What it is |
|---|---|
| `PM_<FORM>.txt` | Block, item, canvas and trigger outline for each of the 12 forms |
| `triggers/PM_<FORM>_triggers.sql` | Full trigger and program-unit text, ready to paste into Forms Builder |
| `lib/PM_LIB.pll.sql` | Library: PM_MSG, PM_FMT, PM_ROLE, PM_ERR, PM_LOV, PM_NAV |
| `menus/PM_MENU.txt` | Menu module with role-based enabling |

## Conventions

- Forms hand off context through globals (for example GLOBAL.PM_CUSTOMER_ID, GLOBAL.PM_POLICY_NO,
  GLOBAL.PM_CLAIM_MODE). The receiving form reads each one with `PM_NAV.take_global`, which
  defaults, reads and erases it, so an unset global never raises FRM-40815.
- Base-table blocks for customers and moratoriums do their DML in ON-INSERT/ON-UPDATE through
  package calls. COMMIT_FORM then commits. Button triggers that call server procedures outside
  a commit use `PM_NAV.commit_server_work`.
- Forms client PL/SQL cannot read stored-package constants. Where a limit is shared, the form
  uses a literal with a comment naming the package constant.

## Static checks done (not compilation)

- Every `pm_*.proc(...)` call was compared with the package specs for name and argument count.
  No mismatches were found.
- Every base-table item was compared with the DDL columns, and every `:BLOCK.ITEM` used in the
  trigger files was compared with the items declared in the spec.
