-- pm_dashboard.pkb
-- See pm_dashboard.pks. Oracle 8i-compatible. NOT compiled or executed in this sandbox.

CREATE OR REPLACE PACKAGE BODY pm_dashboard AS

  PROCEDURE tiles(p_open_claims     OUT NUMBER,
                  p_active_policies OUT NUMBER,
                  p_my_tasks        OUT NUMBER,
                  p_overdue         OUT NUMBER) IS
    v_user  NUMBER       := pm_security.current_user_id;
    v_role  VARCHAR2(12) := pm_security.current_role;
    v_inv   NUMBER       := 0;
    v_tasks NUMBER;
  BEGIN
    IF pm_security.has_perm('claims') = 1 THEN
      IF v_role = 'ADJUSTER' THEN
        SELECT COUNT(*) INTO p_open_claims
          FROM PM_CLAIMS WHERE status IN ('OPEN', 'INVESTIG') AND adjuster_id = v_user;
      ELSE
        SELECT COUNT(*) INTO p_open_claims FROM PM_CLAIMS WHERE status IN ('OPEN', 'INVESTIG');
      END IF;
    ELSE
      p_open_claims := NULL;     -- the form shows "n/a" for a tile the role may not see
    END IF;

    IF pm_security.has_perm('policies') = 1 THEN
      SELECT COUNT(*) INTO p_active_policies FROM PM_POLICIES WHERE status = 'ACTIVE';
    ELSE
      p_active_policies := NULL;
    END IF;

    SELECT COUNT(*) INTO p_my_tasks FROM PM_TASKS WHERE user_id = v_user AND status = 'OPEN';

    SELECT COUNT(*) INTO v_tasks
      FROM PM_TASKS WHERE user_id = v_user AND status = 'OPEN' AND due_date < TRUNC(SYSDATE);
    IF pm_security.has_perm('billing') = 1 THEN
      SELECT COUNT(*) INTO v_inv FROM PM_INVOICES WHERE status = 'OVERDUE';
    END IF;
    p_overdue := v_tasks + v_inv;
  END tiles;

  FUNCTION pending_referrals RETURN NUMBER IS
    v_count NUMBER;
  BEGIN
    IF pm_security.has_perm('policies.write') = 0 THEN
      RETURN NULL;
    END IF;
    SELECT COUNT(*) INTO v_count FROM PM_REFERRALS WHERE status = 'PENDING';
    RETURN v_count;
  END pending_referrals;

  FUNCTION my_tasks RETURN t_cursor IS
    c      t_cursor;
    v_user NUMBER := pm_security.current_user_id;
  BEGIN
    OPEN c FOR
      SELECT task_id, title, due_date,
             DECODE(SIGN(TRUNC(SYSDATE) - due_date), 1, 'Y', 'N') overdue_flag,
             policy_id, claim_id
        FROM PM_TASKS
       WHERE user_id = v_user AND status = 'OPEN'
       ORDER BY due_date, task_id;
    RETURN c;
  END my_tasks;

  PROCEDURE complete_task(p_task_id IN NUMBER) IS
    v_user NUMBER := pm_security.current_user_id;
  BEGIN
    UPDATE PM_TASKS
       SET status = 'DONE', done_at = SYSDATE
     WHERE task_id = p_task_id AND user_id = v_user AND status = 'OPEN';
    IF SQL%ROWCOUNT = 0 THEN
      -- Same message for "not yours" and "missing" so task ids of other users are not revealed.
      RAISE_APPLICATION_ERROR(pm_security.c_not_found, 'Open task not found.');
    END IF;
    pm_security.audit('TASK_DONE', 'PM_TASKS', p_task_id);
  END complete_task;

  PROCEDURE add_task(p_title IN VARCHAR2, p_due_date IN DATE, p_task_id OUT NUMBER) IS
  BEGIN
    IF TRIM(p_title) IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Task title is required.');
    END IF;
    IF p_due_date IS NULL THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Due date is required.');
    END IF;
    SELECT SEQ_TASKS.NEXTVAL INTO p_task_id FROM DUAL;
    INSERT INTO PM_TASKS (task_id, user_id, title, due_date, status, created_at)
    VALUES (p_task_id, pm_security.current_user_id, SUBSTR(TRIM(p_title), 1, 100), TRUNC(p_due_date),
            'OPEN', SYSDATE);
    pm_security.audit('TASK_ADD', 'PM_TASKS', p_task_id);
  END add_task;

  FUNCTION recent_activity RETURN t_cursor IS
    c      t_cursor;
    v_user NUMBER := pm_security.current_user_id;
  BEGIN
    -- Top-N needs ORDER BY inside an inline view. The 8i PL/SQL parser rejects that in static SQL
    -- (the SQL engine accepts it from 8.1.5), so the cursor is opened from a string with a bind.
    OPEN c FOR
      'SELECT logged_at, action, entity, entity_id, detail ' ||
      '  FROM (SELECT logged_at, action, entity, entity_id, detail ' ||
      '          FROM PM_AUDIT_LOG ' ||
      '         WHERE user_id = :u ' ||
      '         ORDER BY logged_at DESC, audit_id DESC) ' ||
      ' WHERE ROWNUM <= 20'
      USING v_user;
    RETURN c;
  END recent_activity;

END pm_dashboard;
/
