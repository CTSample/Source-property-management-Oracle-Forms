# Research record: Oracle Forms, era 2000-2005

Recorded: 2026-12-11. Research step of the sample-application-generator skill.

## Verified in this session (fetched, HTTP 200)

1. Wikipedia, "Oracle Forms" (https://en.wikipedia.org/wiki/Oracle_Forms, last edited 28 Nov 2026 per page footer).
   - Forms 4.0 shipped with Oracle 6 (GUI, Windows and X). Source files are .fmb, .pll, .olb; runtime files are .fmx, .plx.
   - Forms 4.5 (Oracle 7) was a new IDE based on Object Navigator and property sheets.
   - Forms 5 accompanied Oracle 7.
   - Forms 6 accompanied Oracle 8.0; Forms 6i accompanied Oracle 8i. Forms Server and web deployment were introduced in this line.
   - Forms 9i (Oracle 9i) removed the Windows client-server runtime; three-tier browser delivery became the only option.
   - Forms 10g is Forms 9.0.4 rebadged. Forms 10gR2 is 10.1.2.0.2.
   - Forms 14.1.2.0.0 was released 20 Dec 2024 (Wikipedia cites an Oracle Forums announcement).
2. Oracle docs, Forms 14.1.2 release notes, "What's New" (https://docs.oracle.com/en/middleware/developer-tools/forms/14.1.2/releasenotes-fnr/whats-new-this-release.html). Confirms current-release features only; not relevant to 2000-2005 behaviour.
3. Oracle documentation index (https://docs.oracle.com/cd/A87860_01/doc/index.htm) returned HTTP 200, but the body is JavaScript-rendered and no text was extractable.

## Not verified (blocking for a fully sourced build)

- Forms 6i exact release date and its Windows 2000 / XP client certification.
- Forms 6i client requirements for Oracle 8i SQL*Net and the Net8 client version.
- Oracle 8i (8.1.7) Windows client install requirements and the ODBC/OCI driver version.
- Forms 6i Built-in and PL/SQL reference details, which are needed for accurate trigger code.

These items must be verified or labelled "unverified" in the README before the build is called complete.

## Consequence for the build

Forms 6i is the best fit for a Windows client-server desktop in 2000-2005, because 9i and later
removed the Windows client-server runtime. Oracle 8i is the matching database. The Forms
runtime, Builder, Oracle database and PL/SQL compiler are not present in the build sandbox. The
deliverable is therefore original Forms 6i / Oracle 8i source (text form specs, trigger PL/SQL,
packages, DDL and scripts), with no simulator or stand-in. The era facts listed above as
unverified remain unverified, as do the 6i built-in details used in the trigger text.

## Reference application

The module set and business rules follow the user-supplied `dotnetthickclient_code` reference
(VB.NET WinForms, SQL Server, T-SQL procedures). See `docs/reference-mapping.md`.
