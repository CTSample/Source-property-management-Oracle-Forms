-- pm_audit.pks
-- Read access to PM_AUDIT_LOG for the Audit Viewer (Admin > Audit Viewer in the reference application).
-- The permission check ('audit', ADMIN only) is enforced here so the form cannot bypass it.
-- Oracle 8i-compatible PL/SQL. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE pm_audit AS

  TYPE t_cursor IS REF CURSOR;

  c_max_rows CONSTANT NUMBER := 500;
  c_max_days CONSTANT NUMBER := 92;

  -- Any filter may be NULL. The date range is required and limited to c_max_days.
  -- Columns: audit_id, logged_at, username, action, entity, entity_id, detail
  FUNCTION search(p_from     IN DATE,
                  p_to       IN DATE,
                  p_username IN VARCHAR2,
                  p_entity   IN VARCHAR2,
                  p_action   IN VARCHAR2) RETURN t_cursor;

  -- Number of rows the same filters would match (shown when the list is capped).
  FUNCTION match_count(p_from     IN DATE,
                       p_to       IN DATE,
                       p_username IN VARCHAR2,
                       p_entity   IN VARCHAR2,
                       p_action   IN VARCHAR2) RETURN NUMBER;

  -- Full history of one record, oldest first (used from the detail button).
  FUNCTION history(p_entity IN VARCHAR2, p_entity_id IN NUMBER) RETURN t_cursor;

END pm_audit;
/
