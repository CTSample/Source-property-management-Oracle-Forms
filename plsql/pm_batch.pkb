-- pm_batch.pkb
-- The job log is PM_AUDIT_LOG itself (there is no separate job table in the model). Step rows carry
-- the step name, outcome and row count in the detail text, e.g. 'OVERDUE ok rows=12'.

CREATE OR REPLACE PACKAGE BODY pm_batch AS

  ------------------------------------------------------------------ logging

  PROCEDURE log_step(p_step IN VARCHAR2, p_outcome IN VARCHAR2, p_rows IN NUMBER, p_msg IN VARCHAR2 DEFAULT NULL) IS
  BEGIN
    pm_security.audit('BATCH_STEP', 'PM_BATCH', NULL,
                      p_step || ' ' || p_outcome || ' rows=' || TO_CHAR(NVL(p_rows, 0))
                      || NVL2(p_msg, ' ' || p_msg, ''));
  END log_step;

  FUNCTION is_running RETURN BOOLEAN IS
    v_start NUMBER;
    v_end   NUMBER;
  BEGIN
    SELECT NVL(MAX(audit_id), 0)
      INTO v_start
      FROM PM_AUDIT_LOG
     WHERE action = 'BATCH_START'
       AND logged_at >= TRUNC(SYSDATE);

    IF v_start = 0 THEN
      RETURN FALSE;
    END IF;

    SELECT COUNT(*)
      INTO v_end
      FROM PM_AUDIT_LOG
     WHERE action = 'BATCH_END'
       AND audit_id > v_start;

    RETURN v_end = 0;
  END is_running;

  ------------------------------------------------------------------ steps

  PROCEDURE step_overdue(p_count OUT NUMBER) IS
  BEGIN
    pm_security.require_perm('batch');
    -- pm_billing owns the grace-period rule; reuse it rather than copying the UPDATE.
    pm_billing.mark_overdue(p_count);
    log_step(c_step_overdue, 'ok', p_count);
  END step_overdue;

  PROCEDURE step_expire(p_count OUT NUMBER) IS
  BEGIN
    pm_security.require_perm('batch');
    pm_billing.expire_policies(p_count);
    log_step(c_step_expire, 'ok', p_count);
  END step_expire;

  PROCEDURE step_renewal_notices(p_count OUT NUMBER) IS
    CURSOR c_due IS
      SELECT po.policy_id, po.policy_no, po.expiry_date
        FROM PM_POLICIES po
       WHERE po.status = 'ACTIVE'
         AND po.expiry_date >= TRUNC(SYSDATE)
         AND po.expiry_date <= TRUNC(SYSDATE) + c_renewal_window
         AND NOT EXISTS (SELECT 1
                           FROM PM_AUDIT_LOG al
                          WHERE al.action = 'RENEWAL_NOTICE'
                            AND al.entity = 'PM_POLICIES'
                            AND al.entity_id = po.policy_id
                            AND al.detail LIKE '%' || TO_CHAR(po.expiry_date, 'YYYY-MM-DD'))
       ORDER BY po.expiry_date, po.policy_id;
  BEGIN
    pm_security.require_perm('batch');
    p_count := 0;

    -- Printing and mailing the notice is outside the database; this row is the hand-off record
    -- that the print queue reads. The expiry date at the end of the detail makes the row unique
    -- per policy term, so a renewed policy is noticed again next year.
    FOR r IN c_due LOOP
      pm_security.audit('RENEWAL_NOTICE', 'PM_POLICIES', r.policy_id,
                        r.policy_no || ' expires ' || TO_CHAR(r.expiry_date, 'YYYY-MM-DD'));
      p_count := p_count + 1;
    END LOOP;

    log_step(c_step_notices, 'ok', p_count);
  END step_renewal_notices;

  PROCEDURE step_audit_purge(p_retention_days IN NUMBER DEFAULT NULL, p_count OUT NUMBER) IS
    v_days   NUMBER := NVL(p_retention_days, c_default_retention);
    v_cutoff DATE;
    v_n      NUMBER;
  BEGIN
    pm_security.require_perm('batch');

    IF v_days <> TRUNC(v_days) OR v_days < c_min_retention THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation,
        'Retention must be a whole number of at least ' || TO_CHAR(c_min_retention) || ' days.');
    END IF;

    v_cutoff := TRUNC(SYSDATE) - v_days;
    p_count := 0;

    -- Delete in chunks and commit between them so rollback space stays bounded.
    LOOP
      DELETE FROM PM_AUDIT_LOG
       WHERE logged_at < v_cutoff
         AND ROWNUM <= c_purge_chunk;
      v_n := SQL%ROWCOUNT;
      p_count := p_count + v_n;
      COMMIT;
      EXIT WHEN v_n < c_purge_chunk;
    END LOOP;

    -- Logged after the purge so the record of the purge itself survives it.
    log_step(c_step_purge, 'ok', p_count, 'older than ' || TO_CHAR(v_cutoff, 'YYYY-MM-DD'));
  END step_audit_purge;

  ------------------------------------------------------------------ orchestration

  PROCEDURE run_nightly(p_retention_days IN NUMBER DEFAULT NULL, p_failed OUT NUMBER) IS
    v_count NUMBER;
  BEGIN
    pm_security.require_perm('batch');

    IF is_running THEN
      RAISE_APPLICATION_ERROR(pm_security.c_conflict, 'A nightly run is already in progress.');
    END IF;

    p_failed := 0;
    pm_security.audit('BATCH_START', 'PM_BATCH', NULL, 'nightly');
    COMMIT;

    -- Order matters: invoices go overdue first, then policies expire, then notices are produced
    -- for what remains active, and the purge runs last so it never removes today's notices.
    BEGIN
      step_overdue(v_count);
      COMMIT;
    EXCEPTION
      WHEN OTHERS THEN
        ROLLBACK;
        p_failed := p_failed + 1;
        log_step(c_step_overdue, 'FAILED', 0, SUBSTR(SQLERRM, 1, 100));
        COMMIT;
    END;

    BEGIN
      step_expire(v_count);
      COMMIT;
    EXCEPTION
      WHEN OTHERS THEN
        ROLLBACK;
        p_failed := p_failed + 1;
        log_step(c_step_expire, 'FAILED', 0, SUBSTR(SQLERRM, 1, 100));
        COMMIT;
    END;

    BEGIN
      step_renewal_notices(v_count);
      COMMIT;
    EXCEPTION
      WHEN OTHERS THEN
        ROLLBACK;
        p_failed := p_failed + 1;
        log_step(c_step_notices, 'FAILED', 0, SUBSTR(SQLERRM, 1, 100));
        COMMIT;
    END;

    BEGIN
      step_audit_purge(p_retention_days, v_count);
    EXCEPTION
      WHEN OTHERS THEN
        ROLLBACK;
        p_failed := p_failed + 1;
        log_step(c_step_purge, 'FAILED', 0, SUBSTR(SQLERRM, 1, 100));
        COMMIT;
    END;

    pm_security.audit('BATCH_END', 'PM_BATCH', NULL, 'failed=' || TO_CHAR(p_failed));
    COMMIT;
  END run_nightly;

  FUNCTION job_log(p_days IN NUMBER DEFAULT 7) RETURN t_cursor IS
    v_cur  t_cursor;
    v_days NUMBER := NVL(p_days, 7);
  BEGIN
    pm_security.require_perm('batch');
    IF v_days < 1 OR v_days > 365 THEN
      RAISE_APPLICATION_ERROR(pm_security.c_validation, 'Days must be between 1 and 365.');
    END IF;

    OPEN v_cur FOR
      SELECT logged_at, action, detail
        FROM PM_AUDIT_LOG
       WHERE action IN ('BATCH_START', 'BATCH_STEP', 'BATCH_END', 'BATCH_OVERDUE', 'BATCH_EXPIRE')
         AND logged_at >= TRUNC(SYSDATE) - v_days
       ORDER BY audit_id DESC;

    RETURN v_cur;
  END job_log;

END pm_batch;
/
