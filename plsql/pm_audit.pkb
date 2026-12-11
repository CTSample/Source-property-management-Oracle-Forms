-- pm_audit.pkb
-- Oracle 8i-compatible PL/SQL: static SQL with bind variables, no CASE, no scalar subqueries in a
-- SELECT list. Top-N with ORDER BY uses an inline view in dynamic SQL (8i static PL/SQL SQL does not
-- accept ORDER BY inside an inline view). NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE BODY pm_audit AS

  PROCEDURE check_range(p_from IN DATE, p_to IN DATE) IS
  BEGIN
    IF p_from IS NULL OR p_to IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'From and To dates are required.');
    END IF;
    IF p_to < p_from THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'To date is before From date.');
    END IF;
    IF p_to - p_from > c_max_days THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation,
        'The date range is limited to ' || TO_CHAR(c_max_days) || ' days.');
    END IF;
  END check_range;

  FUNCTION search(p_from     IN DATE,
                  p_to       IN DATE,
                  p_username IN VARCHAR2,
                  p_entity   IN VARCHAR2,
                  p_action   IN VARCHAR2) RETURN t_cursor IS
    c        t_cursor;
    v_user   VARCHAR2(30) := UPPER(TRIM(p_username));
    v_entity VARCHAR2(30) := UPPER(TRIM(p_entity));
    v_action VARCHAR2(30) := UPPER(TRIM(p_action));
  BEGIN
    pm_security.require_perm('audit');
    check_range(p_from, p_to);
    OPEN c FOR
      'SELECT * FROM (' ||
      ' SELECT a.audit_id, a.logged_at, NVL(u.username, ''(system)'') username,' ||
      '        a.action, a.entity, a.entity_id, a.detail' ||
      '   FROM PM_AUDIT_LOG a, PM_USERS u' ||
      '  WHERE u.user_id (+) = a.user_id' ||
      '    AND a.logged_at >= TRUNC(:f) AND a.logged_at < TRUNC(:t) + 1' ||
      '    AND (:u IS NULL OR UPPER(u.username) = :u2)' ||
      '    AND (:e IS NULL OR a.entity = :e2)' ||
      '    AND (:a IS NULL OR a.action LIKE :a2 || ''%'')' ||
      '  ORDER BY a.logged_at DESC, a.audit_id DESC)' ||
      ' WHERE ROWNUM <= :m'
      USING p_from, p_to, v_user, v_user, v_entity, v_entity, v_action, v_action, c_max_rows;
    RETURN c;
  END search;

  FUNCTION match_count(p_from     IN DATE,
                       p_to       IN DATE,
                       p_username IN VARCHAR2,
                       p_entity   IN VARCHAR2,
                       p_action   IN VARCHAR2) RETURN NUMBER IS
    v_user   VARCHAR2(30) := UPPER(TRIM(p_username));
    v_entity VARCHAR2(30) := UPPER(TRIM(p_entity));
    v_action VARCHAR2(30) := UPPER(TRIM(p_action));
    v_count  NUMBER;
  BEGIN
    pm_security.require_perm('audit');
    check_range(p_from, p_to);
    SELECT COUNT(*)
      INTO v_count
      FROM PM_AUDIT_LOG a, PM_USERS u
     WHERE u.user_id (+) = a.user_id
       AND a.logged_at >= TRUNC(p_from) AND a.logged_at < TRUNC(p_to) + 1
       AND (v_user IS NULL OR UPPER(u.username) = v_user)
       AND (v_entity IS NULL OR a.entity = v_entity)
       AND (v_action IS NULL OR a.action LIKE v_action || '%');
    RETURN v_count;
  END match_count;

  FUNCTION history(p_entity IN VARCHAR2, p_entity_id IN NUMBER) RETURN t_cursor IS
    c t_cursor;
  BEGIN
    pm_security.require_perm('audit');
    IF p_entity IS NULL OR p_entity_id IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Select an audit row with an entity first.');
    END IF;
    OPEN c FOR
      SELECT a.audit_id, a.logged_at, NVL(u.username, '(system)') username,
             a.action, a.entity, a.entity_id, a.detail
        FROM PM_AUDIT_LOG a, PM_USERS u
       WHERE u.user_id (+) = a.user_id
         AND a.entity = UPPER(p_entity)
         AND a.entity_id = p_entity_id
         AND ROWNUM <= c_max_rows
       ORDER BY a.logged_at, a.audit_id;
    RETURN c;
  END history;

END pm_audit;
/
