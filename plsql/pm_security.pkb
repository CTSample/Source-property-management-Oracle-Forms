-- pm_security.pkb
-- Permission matrix. forms/menus/PM_MENU.txt and PM_LIB.PM_ROLE read it through has_perm.

CREATE OR REPLACE PACKAGE BODY pm_security AS

  FUNCTION current_user_row RETURN PM_USERS%ROWTYPE IS
    r PM_USERS%ROWTYPE;
  BEGIN
    SELECT *
      INTO r
      FROM PM_USERS
     WHERE UPPER(username) = UPPER(USER)
       AND active_flag = 'Y';
    RETURN r;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(c_forbidden, 'No active application user for ' || USER || '.');
  END current_user_row;

  FUNCTION current_user_id RETURN NUMBER IS
  BEGIN
    RETURN current_user_row.user_id;
  END current_user_id;

  FUNCTION current_role RETURN VARCHAR2 IS
  BEGIN
    RETURN current_user_row.role_code;
  END current_role;

  FUNCTION has_perm(p_perm IN VARCHAR2) RETURN NUMBER IS
    v_role VARCHAR2(12);
  BEGIN
    v_role := current_role;

    IF v_role = 'ADMIN' AND p_perm IN ('customers', 'customers.write', 'policies', 'policies.write',
                                      'claims', 'claims.write', 'payments.approve', 'audit', 'export',
                                      'batch', 'billing') THEN
      RETURN 1;
    END IF;

    IF v_role = 'ADJUSTER' AND p_perm IN ('customers', 'policies', 'claims', 'claims.write',
                                         'payments.request', 'export') THEN
      RETURN 1;
    END IF;

    IF v_role = 'UNDERWRITER' AND p_perm IN ('customers', 'customers.write', 'policies', 'policies.write',
                                            'export', 'billing') THEN
      RETURN 1;
    END IF;

    IF v_role = 'CLERK' AND p_perm IN ('customers', 'customers.write') THEN
      RETURN 1;
    END IF;

    RETURN 0;
  END has_perm;

  PROCEDURE require_perm(p_perm IN VARCHAR2) IS
  BEGIN
    IF has_perm(p_perm) = 0 THEN
      RAISE_APPLICATION_ERROR(c_forbidden, 'Your role does not allow this action.');
    END IF;
  END require_perm;

  PROCEDURE audit(p_action IN VARCHAR2,
                  p_entity IN VARCHAR2,
                  p_entity_id IN NUMBER,
                  p_detail IN VARCHAR2 DEFAULT NULL) IS
  BEGIN
    INSERT INTO PM_AUDIT_LOG (audit_id, user_id, action, entity, entity_id, detail, logged_at)
    VALUES (SEQ_AUDIT_LOG.NEXTVAL, current_user_id, SUBSTR(p_action, 1, 30), SUBSTR(p_entity, 1, 30),
            p_entity_id, SUBSTR(p_detail, 1, 200), SYSDATE);
  END audit;

END pm_security;
/
