-- pm_security.pks
-- Package specification: identity, role permissions and audit.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox (no Oracle available).

CREATE OR REPLACE PACKAGE pm_security AS

  -- Error codes used across the application (shared by all packages).
  c_validation CONSTANT PLS_INTEGER := -20001;
  c_forbidden  CONSTANT PLS_INTEGER := -20002;
  c_conflict   CONSTANT PLS_INTEGER := -20003;
  c_not_found  CONSTANT PLS_INTEGER := -20004;

  -- The application user is the database user (USER). It must map to an active row in PM_USERS.
  FUNCTION current_user_id RETURN NUMBER;
  FUNCTION current_role RETURN VARCHAR2;

  -- Returns 1 if the current role holds the permission, else 0.
  FUNCTION has_perm(p_perm IN VARCHAR2) RETURN NUMBER;

  -- Raises c_forbidden if the current role does not hold the permission.
  PROCEDURE require_perm(p_perm IN VARCHAR2);

  -- Writes one row to PM_AUDIT_LOG for the current user.
  PROCEDURE audit(p_action IN VARCHAR2,
                  p_entity IN VARCHAR2,
                  p_entity_id IN NUMBER,
                  p_detail IN VARCHAR2 DEFAULT NULL);

END pm_security;
/
