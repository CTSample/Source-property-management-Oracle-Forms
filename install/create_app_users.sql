REM ============================================================
REM create_app_users.sql - database authorization for the Forms client (Oracle 8i)
REM Run ONCE as a DBA (not PM_OWNER) AFTER install.sql:
REM   sqlplus system@PMDEV @install\create_app_users.sql
REM Not executed in this sandbox (no Oracle 8i instance available).
REM
REM Model: the client logs on as a personal Oracle account whose name equals a PM_USERS.username.
REM   * Tables are owned by PM_OWNER; the role PM_APP_ROLE has SELECT only (no INSERT/UPDATE/DELETE).
REM   * All changes go through EXECUTE on the PM_* packages, which call pm_security.require_perm.
REM   * PM_USERS (salt, hash) is NOT readable; the client reads the PM_USERS_V view instead.
REM   * No passwords appear in this file. Create each account with your site process, for example
REM       CREATE USER <name> IDENTIFIED BY <set-at-creation> DEFAULT TABLESPACE users;
REM       GRANT CREATE SESSION, PM_APP_ROLE TO <name>;
REM     and force a change at first logon (PASSWORD EXPIRE).
REM ============================================================
SET ECHO ON
SET DEFINE OFF
WHENEVER SQLERROR CONTINUE

CREATE ROLE PM_APP_ROLE;

DECLARE
  CURSOR c_obj IS
    SELECT object_name, object_type FROM ALL_OBJECTS
     WHERE owner = 'PM_OWNER'
       AND object_type IN ('TABLE', 'VIEW', 'PACKAGE')
       AND object_name LIKE 'PM\_%' ESCAPE '\'
       AND object_name NOT IN ('PM_USERS');
BEGIN
  FOR r IN c_obj LOOP
    IF r.object_type = 'PACKAGE' THEN
      EXECUTE IMMEDIATE 'GRANT EXECUTE ON PM_OWNER.' || r.object_name || ' TO PM_APP_ROLE';
    ELSE
      EXECUTE IMMEDIATE 'GRANT SELECT ON PM_OWNER.' || r.object_name || ' TO PM_APP_ROLE';
    END IF;
    BEGIN
      EXECUTE IMMEDIATE 'CREATE PUBLIC SYNONYM ' || r.object_name || ' FOR PM_OWNER.' || r.object_name;
    EXCEPTION
      WHEN OTHERS THEN
        NULL; -- synonym already exists
    END;
  END LOOP;
END;
/

REM The packages are definer-rights (PM_OWNER), so they can change tables the client cannot. USER inside them
REM is still the logged-on session account, which pm_security maps to PM_USERS.

REM Seeded application users (usernames only): admin1, admin2, adj1, adj2, adj3, uw1, uw2, uw3, clerk1, clerk2.
REM Create one Oracle account for each as described above, then:
REM   GRANT PM_APP_ROLE TO <name>;
PROMPT Role PM_APP_ROLE and public synonyms created. Review USER_ERRORS / DBA_SYNONYMS.
